using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Text;
using System.Text.Json.Nodes;
using System.Threading;
using System.Threading.Tasks;

namespace LogSpy;

/// <summary>
/// Records the HttpClient calls that pass through it. It never changes a request: it does not
/// touch headers, never buffers a request body it does not already hold in memory and passes the
/// original request on. A response body is copied while the app reads it, so streaming still streams.
/// When LOGSPY is off or paused it forwards the request as it is.
/// </summary>
public sealed class LogSpyHttpHandler : DelegatingHandler
{
    private const int BodyPreviewBytes = 204800;
    private readonly LogSpyClient _client;

    public LogSpyHttpHandler() : this(LogSpyClient.Shared)
    {
    }

    public LogSpyHttpHandler(LogSpyClient client) => _client = client;

    public LogSpyHttpHandler(HttpMessageHandler innerHandler, LogSpyClient? client = null) : base(innerHandler) =>
        _client = client ?? LogSpyClient.Shared;

    protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
    {
        Capture? capture = null;
        try
        {
            capture = Capture.Begin(_client, request);
        }
        catch
        {
            // Never throw into the host app.
        }

        if (capture is null) return await base.SendAsync(request, cancellationToken).ConfigureAwait(false);

        HttpResponseMessage response;
        try
        {
            response = await base.SendAsync(request, cancellationToken).ConfigureAwait(false);
        }
        catch (Exception e)
        {
            capture.Fail(e);
            throw;
        }

        try
        {
            capture.Headers(response);
            if (response.Content is not null) response.Content = new CapturingContent(response.Content, capture);
            else capture.Done(0, Array.Empty<byte>(), complete: true);
        }
        catch
        {
            // The response goes back as it is.
        }

        return response;
    }

    private sealed class Capture
    {
        private readonly LogSpyClient _client;
        private readonly string _id = LogSpyProtocol.RandomId();
        private readonly string _method;
        private readonly string _url;
        private readonly List<KeyValuePair<string, string>> _requestHeaders;
        private readonly string? _requestBody;
        private readonly long _start = LogSpyProtocol.NowMs();
        private int _status;
        private string _statusText = "";
        private List<KeyValuePair<string, string>>? _responseHeaders;
        private string _responseType = "";
        private int _finished;

        private Capture(LogSpyClient client, HttpRequestMessage request, string? body)
        {
            _client = client;
            _method = request.Method.Method;
            _url = request.RequestUri?.OriginalString ?? "";
            _requestHeaders = Flatten(request.Headers, request.Content?.Headers);
            _requestBody = body;
        }

        public int MaxBodyBytes => _client.MaxBodyBytes;

        public static Capture? Begin(LogSpyClient client, HttpRequestMessage request)
        {
            if (client.ActiveScrubber() is null) return null;
            string? body = null;
            // Only content that already sits in memory is read; anything else is not touched.
            if (request.Content is ByteArrayContent bytes)
            {
                var type = request.Content.Headers.ContentType?.MediaType ?? "";
                // A read-only view of the bytes it already holds: nothing is buffered or changed.
                byte[] raw;
                using (var view = bytes.ReadAsStream())
                using (var copy = new MemoryStream())
                {
                    view.CopyTo(copy);
                    raw = copy.ToArray();
                }

                body = !IsText(type) ? $"(binary, {raw.Length} B)"
                    : raw.Length > client.MaxBodyBytes ? $"(text, {raw.Length} B, over the limit)"
                    : Encoding.UTF8.GetString(raw);
            }
            else if (request.Content is not null)
            {
                body = "(stream)";
            }

            var capture = new Capture(client, request, body);
            capture.Send(1);
            return capture;
        }

        private static List<KeyValuePair<string, string>> Flatten(params System.Net.Http.Headers.HttpHeaders?[] sets)
        {
            var list = new List<KeyValuePair<string, string>>();
            foreach (var set in sets)
            {
                if (set is null) continue;
                foreach (var h in set) list.Add(new KeyValuePair<string, string>(h.Key, string.Join(", ", h.Value)));
            }

            return list;
        }

        public static bool IsText(string mediaType)
        {
            var t = mediaType.ToLowerInvariant();
            return t.Length == 0 || t.StartsWith("text/", StringComparison.Ordinal) || t.Contains("json", StringComparison.Ordinal)
                || t.Contains("xml", StringComparison.Ordinal) || t.Contains("x-www-form-urlencoded", StringComparison.Ordinal)
                || t.Contains("javascript", StringComparison.Ordinal) || t.Contains("yaml", StringComparison.Ordinal)
                || t.Contains("html", StringComparison.Ordinal);
        }

        public void Headers(HttpResponseMessage response)
        {
            _status = (int)response.StatusCode;
            _statusText = response.ReasonPhrase ?? "";
            _responseHeaders = Flatten(response.Headers, response.Content?.Headers);
            _responseType = response.Content?.Headers.ContentType?.ToString() ?? "";
            Send(2);
        }

        public void Fail(Exception e)
        {
            _status = 0;
            Finish(null, 0, e.Message);
        }

        public void Done(long total, byte[] kept, bool complete, string? reason = null)
        {
            var scrubber = _client.ActiveScrubber();
            string? body = null;
            JsonObject? cut = null;
            var max = _client.MaxBodyBytes;
            var text = IsText(_responseType.Split(';')[0]);
            string? note = reason;
            if (scrubber is not null)
            {
                if (!text)
                {
                    body = $"(binary, {total} B)";
                    if (total > max)
                    {
                        body = "";
                        note ??= "Exceed maximum limit";
                    }
                }
                else if (total > max)
                {
                    var keptBytes = Math.Min(kept.Length, Math.Min(max, BodyPreviewBytes));
                    body = DecodeUtf8(kept, keptBytes);
                    cut = new JsonObject { ["kept"] = keptBytes, ["total"] = complete ? total : null };
                    note ??= $"First {keptBytes / 1024} KB of {total / 1024.0 / 1024.0:0.0} MB";
                }
                else
                {
                    body = DecodeUtf8(kept, kept.Length);
                }
            }

            Finish(body, total, note, cut);
        }

        private static string DecodeUtf8(byte[] bytes, int count)
        {
            // A character cut in the middle is left out.
            var decoder = Encoding.UTF8.GetDecoder();
            var chars = new char[Encoding.UTF8.GetMaxCharCount(count)];
            var n = decoder.GetChars(bytes, 0, count, chars, 0, flush: false);
            return new string(chars, 0, n);
        }

        private void Finish(string? body, long total, string? reason, JsonObject? cut = null)
        {
            if (Interlocked.Exchange(ref _finished, 1) == 1) return;
            Send(4, body, reason, cut);
            _ = total;
        }

        private void Send(int readyState, string? responseBody = null, string? reason = null, JsonObject? cut = null)
        {
            try
            {
                var scrubber = _client.ActiveScrubber();
                if (scrubber is null) return;
                var reqType = _requestHeaders.FirstOrDefault(h => h.Key.Equals("content-type", StringComparison.OrdinalIgnoreCase)).Value ?? "";
                var now = LogSpyProtocol.NowMs();
                var item = new JsonObject
                {
                    ["id"] = _id,
                    ["method"] = _method,
                    ["url"] = scrubber.Url(_url),
                    ["requestType"] = "fetch",
                    ["requestHeader"] = HeaderArray(scrubber.Headers(_requestHeaders)),
                    ["requestPayload"] = _requestBody is null ? null : scrubber.Body(_requestBody, reqType),
                    ["postData"] = _requestBody is null ? null : scrubber.Body(_requestBody, reqType),
                    ["withCredentials"] = false,
                    ["status"] = _status,
                    ["statusText"] = scrubber.Text(_statusText),
                    ["readyState"] = readyState,
                    ["response"] = readyState == 4 ? scrubber.Body(responseBody ?? "", _responseType) : "",
                    ["responseReason"] = reason is null ? null : scrubber.Text(reason),
                    ["responseType"] = _responseType,
                    ["responseHeader"] = _responseHeaders is null ? null : HeaderArray(scrubber.Headers(_responseHeaders)),
                    ["startTime"] = _start,
                    ["endTime"] = readyState == 4 ? now : 0,
                    ["costTime"] = readyState == 4 ? now - _start : 0,
                };
                if (cut is not null) item["responseTruncated"] = cut;
                _client.BroadcastNetwork(item);
            }
            catch
            {
                // Never throw into the host app.
            }
        }

        private static JsonArray HeaderArray(IEnumerable<KeyValuePair<string, string>> headers)
        {
            var array = new JsonArray();
            foreach (var h in headers) array.Add(new JsonArray(h.Key, h.Value));
            return array;
        }
    }

    // Passes the response through untouched and copies what the app reads.
    private sealed class CapturingContent : HttpContent
    {
        private readonly HttpContent _inner;
        private readonly Capture _capture;

        public CapturingContent(HttpContent inner, Capture capture)
        {
            _inner = inner;
            _capture = capture;
            foreach (var h in inner.Headers) Headers.TryAddWithoutValidation(h.Key, h.Value);
        }

        protected override Stream CreateContentReadStream(CancellationToken cancellationToken) =>
            new Tee(_inner.ReadAsStream(cancellationToken), _capture);

        protected override async Task<Stream> CreateContentReadStreamAsync() =>
            new Tee(await _inner.ReadAsStreamAsync().ConfigureAwait(false), _capture);

        protected override async Task<Stream> CreateContentReadStreamAsync(CancellationToken cancellationToken) =>
            new Tee(await _inner.ReadAsStreamAsync(cancellationToken).ConfigureAwait(false), _capture);

        protected override void SerializeToStream(Stream stream, System.Net.TransportContext? context, CancellationToken cancellationToken)
        {
            using var source = new Tee(_inner.ReadAsStream(cancellationToken), _capture);
            source.CopyTo(stream);
        }

        protected override async Task SerializeToStreamAsync(Stream stream, System.Net.TransportContext? context) =>
            await SerializeToStreamAsync(stream, context, CancellationToken.None).ConfigureAwait(false);

        protected override async Task SerializeToStreamAsync(Stream stream, System.Net.TransportContext? context, CancellationToken cancellationToken)
        {
            using var source = new Tee(await _inner.ReadAsStreamAsync(cancellationToken).ConfigureAwait(false), _capture);
            await source.CopyToAsync(stream, cancellationToken).ConfigureAwait(false);
        }

        protected override bool TryComputeLength(out long length)
        {
            length = _inner.Headers.ContentLength ?? 0;
            return _inner.Headers.ContentLength.HasValue;
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing) _inner.Dispose();
            base.Dispose(disposing);
        }
    }

    private sealed class Tee : Stream
    {
        private readonly Stream _inner;
        private readonly Capture _capture;
        private readonly MemoryStream _kept = new();
        private readonly long _cap;
        private long _total;
        private bool _ended;

        public Tee(Stream inner, Capture capture)
        {
            _inner = inner;
            _capture = capture;
            _cap = (long)capture.MaxBodyBytes + 1;
        }

        private void Observe(byte[] buffer, int offset, int count)
        {
            if (count <= 0) return;
            _total += count;
            var room = _cap - _kept.Length;
            if (room > 0) _kept.Write(buffer, offset, (int)Math.Min(room, count));
        }

        private void End(string? reason = null)
        {
            if (_ended) return;
            _ended = true;
            try
            {
                _capture.Done(_total, _kept.ToArray(), complete: reason is null, reason);
            }
            catch
            {
                // Never throw into the host app.
            }
        }

        public override int Read(byte[] buffer, int offset, int count)
        {
            var n = _inner.Read(buffer, offset, count);
            try
            {
                if (n == 0) End();
                else Observe(buffer, offset, n);
            }
            catch
            {
                // Never throw into the host app.
            }

            return n;
        }

        public override async Task<int> ReadAsync(byte[] buffer, int offset, int count, CancellationToken cancellationToken)
        {
            var n = await _inner.ReadAsync(buffer.AsMemory(offset, count), cancellationToken).ConfigureAwait(false);
            try
            {
                if (n == 0) End();
                else Observe(buffer, offset, n);
            }
            catch
            {
                // Never throw into the host app.
            }

            return n;
        }

        public override async ValueTask<int> ReadAsync(Memory<byte> buffer, CancellationToken cancellationToken = default)
        {
            var n = await _inner.ReadAsync(buffer, cancellationToken).ConfigureAwait(false);
            try
            {
                if (n == 0)
                {
                    End();
                }
                else
                {
                    var room = _cap - _kept.Length;
                    _total += n;
                    if (room > 0) _kept.Write(buffer.Span.Slice(0, (int)Math.Min(room, n)));
                }
            }
            catch
            {
                // Never throw into the host app.
            }

            return n;
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing)
            {
                End("The app stopped reading the response");
                _inner.Dispose();
            }

            base.Dispose(disposing);
        }

        public override bool CanRead => _inner.CanRead;
        public override bool CanSeek => false;
        public override bool CanWrite => false;
        public override long Length => throw new NotSupportedException();
        public override long Position { get => throw new NotSupportedException(); set => throw new NotSupportedException(); }
        public override void Flush()
        {
        }

        public override long Seek(long offset, SeekOrigin origin) => throw new NotSupportedException();
        public override void SetLength(long value) => throw new NotSupportedException();
        public override void Write(byte[] buffer, int offset, int count) => throw new NotSupportedException();
    }
}
