import 'dart:async';

import 'package:dart_mcp/server.dart';

import 'api.dart';
import 'session.dart';
import 'tools.dart';
import 'version.dart';

/// The MCP server: registers the tools and maps failures to tool errors.
base class LogspyMcpServer extends MCPServer with ToolsSupport {
  LogspyMcpServer(super.channel, this.tools)
    : super.fromStreamChannel(
        implementation: Implementation(
          name: 'logspy_mcp',
          version: logspyMcpVersion,
        ),
        instructions:
            'Read-only access to devices connected to a LOGSPY '
            'server. Start with list_devices to get an address, '
            'then read_console, read_errors, read_network, get_request, '
            'read_routes or read_system. list_recordings and get_recording '
            'read uploaded recordings.',
      ) {
    final address = Schema.string(
      description: 'Device address from list_devices.',
    );
    final limit = Schema.int(description: 'Max items to return.');
    _add(
      'list_devices',
      'List devices (rooms) connected to the server.',
      Schema.object(
        properties: {
          'project': Schema.string(description: 'Only this project (group).'),
        },
      ),
      tools.listDevices,
    );
    _add(
      'read_console',
      'Read console lines from a device, newest last.',
      Schema.object(
        properties: {
          'address': address,
          'level': Schema.string(
            description: 'One of error, warn, info, log, debug.',
          ),
          'search': Schema.string(description: 'Case-insensitive text filter.'),
          'limit': Schema.int(description: 'Max lines, default 50.'),
        },
        required: ['address'],
      ),
      tools.readConsole,
    );
    _add(
      'read_errors',
      'Read console errors with stack traces, newest last.',
      Schema.object(
        properties: {'address': address, 'limit': limit},
        required: ['address'],
      ),
      tools.readErrors,
    );
    _add(
      'read_network',
      'List network requests (method, status, url, duration, id).',
      Schema.object(
        properties: {
          'address': address,
          'failed_only': Schema.bool(
            description: 'Only requests that failed (status 0 or >= 400).',
          ),
          'search': Schema.string(description: 'Text to find in the URL.'),
          'limit': Schema.int(description: 'Max requests, default 50.'),
        },
        required: ['address'],
      ),
      tools.readNetwork,
    );
    _add(
      'get_request',
      'Full request and response (headers, bodies up to 20 KB) plus a cURL.',
      Schema.object(
        properties: {
          'address': address,
          'id': Schema.string(description: 'Request id from read_network.'),
        },
        required: ['address', 'id'],
      ),
      tools.getRequest,
    );
    _add(
      'read_routes',
      'Navigation steps (route changes) of a device.',
      Schema.object(
        properties: {'address': address, 'limit': limit},
        required: ['address'],
      ),
      tools.readRoutes,
    );
    _add(
      'read_system',
      'System details of a device: OS, app, screen, locale, app storage.',
      Schema.object(properties: {'address': address}, required: ['address']),
      tools.readSystem,
    );
    _add(
      'list_recordings',
      'List uploaded recordings with fileId, title, note and device.',
      Schema.object(
        properties: {
          'limit': Schema.int(description: 'Max recordings, default 20.'),
        },
      ),
      tools.listRecordings,
    );
    _add(
      'get_recording',
      'Decoded summary of an uploaded recording.',
      Schema.object(
        properties: {
          'file_id': Schema.string(description: 'fileId from list_recordings.'),
          'types': Schema.list(
            items: Schema.string(),
            description: 'Any of console, network. Default both.',
          ),
          'limit': Schema.int(description: 'Max items per type, default 50.'),
        },
        required: ['file_id'],
      ),
      tools.getRecording,
    );
  }

  final LogspyTools tools;

  void _add(
    String name,
    String description,
    ObjectSchema schema,
    Future<String> Function(Map<String, Object?>) handler,
  ) {
    registerTool(
      Tool(
        name: name,
        description: description,
        inputSchema: schema,
        annotations: ToolAnnotations(readOnlyHint: true, title: name),
      ),
      (request) => runTool(handler, request.arguments ?? const {}),
    );
  }

  @override
  Future<void> shutdown() async {
    await tools.sessions.dispose();
    tools.api.close();
    await super.shutdown();
  }
}

/// Runs [handler] and turns any failure into a tool error result.
Future<CallToolResult> runTool(
  Future<String> Function(Map<String, Object?>) handler,
  Map<String, Object?> args,
) async {
  try {
    final text = await handler(args);
    return CallToolResult(content: [TextContent(text: text)]);
  } on LogspyException catch (e) {
    return CallToolResult(
      content: [TextContent(text: e.message)],
      isError: true,
    );
  } catch (e, st) {
    logErr('tool failed: $e\n$st');
    return CallToolResult(
      content: [TextContent(text: redact('Unexpected error: $e'))],
      isError: true,
    );
  }
}
