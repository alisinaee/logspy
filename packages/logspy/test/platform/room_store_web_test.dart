@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/platform/room_store_web.dart';
import 'package:web/web.dart' as web;

void main() {
  setUp(() => web.window.sessionStorage.clear());

  void leavePage() => web.window.dispatchEvent(web.Event('pagehide'));

  String keyOf(String project) => 'logspy.room.$project.${web.document.baseURI}';

  // What a new page does not have.
  void newPage(String project) => globalContext.delete(keyOf(project).toJS);

  test('the text is stored only when the page goes, and handed out once', () async {
    await TabRoomStore('shop').keep('kept');
    expect(web.window.sessionStorage.length, 0);

    leavePage();
    expect(web.window.sessionStorage.length, 1);
    newPage('shop');
    final next = TabRoomStore('shop');
    expect(await next.take(), 'kept');
    expect(await next.take(), isNull);
    expect(web.window.sessionStorage.length, 0);
  });

  test('a page back from the page cache has nothing stored', () async {
    await TabRoomStore('mail').keep('kept');
    leavePage();
    web.window.dispatchEvent(web.Event('pageshow'));
    expect(web.window.sessionStorage.getItem(keyOf('mail')), isNull);

    leavePage();
    expect(web.window.sessionStorage.getItem(keyOf('mail')), 'kept');
  });

  test('a duplicated tab gets nothing while the page is open', () async {
    await TabRoomStore('news').keep('kept');
    newPage('news');
    expect(await TabRoomStore('news').take(), isNull);
  });

  test('after a hot restart the same page gives the text again', () async {
    await TabRoomStore('game').keep('kept');
    expect(await TabRoomStore('game').take(), 'kept');
  });

  test('projects are kept apart and an empty text removes the item', () async {
    final store = TabRoomStore('blog');
    await store.keep('kept');
    leavePage();
    expect(await TabRoomStore('other').take(), isNull);

    await store.keep('');
    leavePage();
    // Stores of earlier tests still listen in this page, so look at one key.
    expect(web.window.sessionStorage.getItem(keyOf('blog')), isNull);
    expect(await TabRoomStore('blog').take(), isNull);
  });
}
