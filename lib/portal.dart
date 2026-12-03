import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:intl/intl.dart';

import 'model.dart';
import 'windows_title_bar.dart';

const _linuxPortal = MethodChannel('com.im7ames.periodify/linuxPortal');
const _bromcomHome = 'https://www.bromcomvle.com/';
const _bromcomHomework = '${_bromcomHome}Homework';
const _signInRequired =
    'Open Scrape homework to sign in to Bromcom, then try Auto scrape again.';
const _homeworkUnavailable =
    'Could not refresh the homework table. Try Auto scrape again or open Scrape homework.';

bool _isHomework(Uri? url) =>
    url?.scheme == 'https' &&
    url?.host == 'www.bromcomvle.com' &&
    url?.port == 443 &&
    url?.path.toLowerCase() == '/homework';

Snapshot _importHomework(String source, Snapshot? previous) {
  final now = DateTime.now();
  final saved =
      previous ??
      Snapshot(lessons: [], week: dayKey(weekStart(now)), scrapedAt: now);
  return saved.refreshHomework(parseHomework(source), now);
}

Future<Snapshot> autoScrapeHomework(Snapshot? previous) async {
  final script = await _homeworkScript(allPages: true);
  String? source;
  if (defaultTargetPlatform == TargetPlatform.linux) {
    final result = await _linuxPortal
        .invokeMapMethod<String, String>('autoHomework', {'script': script})
        .timeout(const Duration(seconds: 58));
    if (result?['status'] == 'signIn') {
      throw const FormatException(_signInRequired);
    }
    source = result?['source'];
  } else {
    source = await _headlessHomework(script);
  }
  if (source == null || source.isEmpty || source.length > 2000000) {
    throw const FormatException(_homeworkUnavailable);
  }
  return _importHomework(source, previous);
}

Future<String> _homeworkScript({required bool allPages}) async {
  final capture = await rootBundle.loadString('browser_extension/capture.js');
  final homework = await rootBundle.loadString('browser_extension/homework.js');
  return '$capture\n$homework\nreturn await readPeriodifyHomework(readPeriodifyTable, $allPages);';
}

Future<String?> _headlessHomework(String script) async {
  final result = Completer<String?>();
  var reading = false;
  void finish([String? value]) {
    if (!result.isCompleted) result.complete(value);
  }

  // The system webview keeps its own session. This view only loads Homework.
  final browser = HeadlessInAppWebView(
    initialUrlRequest: URLRequest(url: WebUri(_bromcomHomework)),
    initialSettings: InAppWebViewSettings(
      javaScriptEnabled: true,
      useShouldOverrideUrlLoading: true,
      supportMultipleWindows: false,
    ),
    shouldOverrideUrlLoading: (_, action) async {
      final url = action.request.url;
      if (action.isForMainFrame && !_isHomework(url)) {
        finish('signIn');
        return NavigationActionPolicy.CANCEL;
      }
      return url?.scheme == 'https'
          ? NavigationActionPolicy.ALLOW
          : NavigationActionPolicy.CANCEL;
    },
    onLoadStop: (controller, url) async {
      if (reading || result.isCompleted || url == null) return;
      if (!_isHomework(url)) {
        if (url.scheme == 'https') finish('signIn');
        return;
      }
      reading = true;
      try {
        final reply = await controller.callAsyncJavaScript(
          functionBody: script,
        );
        finish(reply?.value is String ? reply!.value as String : null);
      } on Exception {
        finish();
      }
    },
    onReceivedError: (_, request, _) {
      if (request.isForMainFrame == true) finish();
    },
    onReceivedHttpError: (_, request, response) {
      if (request.isForMainFrame != true) return;
      final code = response.statusCode;
      finish(code == 401 || code == 403 ? 'signIn' : null);
    },
  );
  try {
    await browser.run().timeout(const Duration(seconds: 8));
    final value = await result.future.timeout(const Duration(seconds: 55));
    if (value == 'signIn') throw const FormatException(_signInRequired);
    return value;
  } on TimeoutException {
    return null;
  } finally {
    finish();
    await browser.dispose();
  }
}

class PortalPage extends StatefulWidget {
  const PortalPage({
    super.key,
    this.previous,
    this.repeatWeeks = 0,
    this.homeworkOnly = false,
  });
  final Snapshot? previous;
  final int repeatWeeks;
  final bool homeworkOnly;
  @override
  State<PortalPage> createState() => _PortalPageState();
}

class _PortalPageState extends State<PortalPage> {
  bool get linux => defaultTargetPlatform == TargetPlatform.linux;
  InAppWebViewController? controller;
  bool busy = false;
  bool finished = false;
  bool homeworkOpen = false;
  String? error;
  double progress = 0;
  final captured = <Snapshot>[];

  @override
  void initState() {
    super.initState();
    homeworkOpen = widget.homeworkOnly;
    if (linux) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(openLinux());
      });
    }
  }

  Future<void> openLinux() async {
    try {
      while (mounted &&
          !finished &&
          ModalRoute.of(context)?.isCurrent == true) {
        final result = await _linuxPortal.invokeMapMethod<String, String>(
          'capture',
          {
            'instruction': error ?? instructions,
            'initialSection': widget.homeworkOnly ? 'Homework' : '',
            'script': await _extract,
            'homeworkScript': await _homeworkScript(allPages: false),
          },
        );
        if (!mounted) return;
        if (result == null) {
          Navigator.pop(context);
          return;
        }
        await scrape(linuxCapture: result);
      }
    } on Exception {
      if (mounted) {
        setState(
          () => error = 'Could not open the Bromcom browser. Try again.',
        );
      }
    } finally {
      try {
        await _linuxPortal.invokeMethod<void>('close');
      } on Exception {
        // The native host may already have closed the browser.
      }
    }
  }

  DateTime? get nextWeek => captured.isEmpty
      ? null
      : DateTime.parse('${captured.first.week}T00:00:00Z')
            .add(Duration(days: captured.length * 7));

  String get instructions {
    if (widget.homeworkOnly || homeworkOpen) {
      return 'Sign in with Microsoft, open Homework, then press Scrape.';
    }
    if (widget.repeatWeeks <= 1) {
      return 'Sign in with Microsoft. Open My Timetable, choose a week, then press Scrape.';
    }
    final week = ScheduleRotation.label(captured.length);
    final next = nextWeek;
    if (next == null) {
      return 'Open My Timetable after signing in. Choose the teaching week that starts your rotation, then scrape $week.';
    }
    return '${ScheduleRotation.label(captured.length - 1)} captured. Select the week starting ${DateFormat('d MMM y').format(next)} in Bromcom, then scrape $week.';
  }

  Future<void> scrape({Map<String, String>? linuxCapture}) async {
    if (busy || (linuxCapture == null && controller == null)) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final url = linuxCapture == null
          ? await controller!.getUrl()
          : Uri.tryParse(linuxCapture['url'] ?? '');
      if (url == null ||
          url.scheme != 'https' ||
          url.host != 'www.bromcomvle.com' ||
          (url.hasPort && url.port != 443) ||
          !['/timetable', '/homework'].contains(url.path.toLowerCase())) {
        throw const FormatException(
          'Sign in with Microsoft and open the timetable or homework table first.',
        );
      }
      if (url.path.toLowerCase() == '/homework') {
        if (captured.isNotEmpty) {
          throw const FormatException(
            'Finish the timetable rotation before scraping homework.',
          );
        }
        final source = linuxCapture == null
            ? (await controller!
                      .callAsyncJavaScript(
                        functionBody: await _homeworkScript(allPages: false),
                      )
                      .timeout(const Duration(seconds: 50)))
                  ?.value
            : linuxCapture['source'];
        final result = _importHomework(
          source as String? ?? '',
          widget.previous,
        );
        if (mounted) {
          finished = true;
          Navigator.pop(context, result);
        }
        return;
      }
      if (widget.homeworkOnly) {
        throw const FormatException(
          'Open Homework in Bromcom, then press Scrape.',
        );
      }
      final source = linuxCapture == null
          ? await controller!.evaluateJavascript(source: await _extract)
          : linuxCapture['source'];
      final result = parseTimetable(source as String? ?? '');
      final next = nextWeek;
      if (next != null && result.week != dayKey(next)) {
        throw FormatException(
          'Select the week starting ${DateFormat('d MMM y').format(next)} for ${ScheduleRotation.label(captured.length)}.',
        );
      }
      if (!mounted) return;
      captured.add(result);
      if (captured.length < widget.repeatWeeks) return;

      final rotation = widget.repeatWeeks == 0
          ? null
          : ScheduleRotation(widget.repeatWeeks, captured.first.teachingWeek);
      final merged = mergeTimetableWeeks(widget.previous, captured, rotation);
      finished = true;
      Navigator.pop(context, merged);
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is FormatException ? e.message : 'Could not read the portal. Please wait for it to load and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<String> get _extract async =>
      '(${await rootBundle.loadString('browser_extension/capture.js')})()';

  @override
  Widget build(BuildContext context) {
    if (linux) {
      return Scaffold(
        appBar: AppBar(title: const Text('Bromcom')),
        body: Center(
          child: error == null
              ? const CircularProgressIndicator()
              : TextButton(onPressed: openLinux, child: Text(error!)),
        ),
      );
    }
    final actions = <Widget>[
      PopupMenuButton<String>(
        tooltip: 'Portal section',
        onSelected: (path) => controller?.loadUrl(
          urlRequest: URLRequest(
            url: WebUri('https://www.bromcomvle.com/$path'),
          ),
        ),
        itemBuilder: (_) => const [
          PopupMenuItem(value: '', child: Text('Sign in')),
          PopupMenuItem(value: 'Timetable', child: Text('Timetable')),
          PopupMenuItem(value: 'Homework', child: Text('Homework')),
        ],
      ),
    ];
    const title = Text('Bromcom', maxLines: 1, overflow: TextOverflow.ellipsis);
    return Scaffold(
      appBar: usesWindowsTitleBar
          ? WindowsTitleBar(
              title: title,
              leading: const BackButton(),
              actions: actions,
            )
          : AppBar(title: title, actions: actions),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(error ?? instructions),
            ),
            if (widget.repeatWeeks > 1)
              LinearProgressIndicator(
                value: captured.length / widget.repeatWeeks,
                semanticsLabel:
                    '${captured.length} of ${widget.repeatWeeks} weeks captured',
              ),
            if (progress < 1) LinearProgressIndicator(value: progress),
            Expanded(
              child: InAppWebView(
                initialUrlRequest: URLRequest(
                  url: WebUri(
                    widget.homeworkOnly ? _bromcomHomework : _bromcomHome,
                  ),
                ),
                initialSettings: InAppWebViewSettings(
                  javaScriptEnabled: true,
                  useShouldOverrideUrlLoading: true,
                  supportMultipleWindows: false,
                ),
                onWebViewCreated: (c) => controller = c,
                onProgressChanged: (_, value) {
                  if (mounted) setState(() => progress = value / 100);
                },
                onLoadStop: (_, url) {
                  if (!mounted) return;
                  final isHomework =
                      url?.host == 'www.bromcomvle.com' &&
                      url?.path.toLowerCase() == '/homework';
                  setState(() {
                    homeworkOpen = isHomework;
                    progress = 1;
                  });
                },
                onReceivedError: (_, request, _) {
                  if (!mounted || request.isForMainFrame != true) return;
                  setState(() {
                    progress = 1;
                    error = 'Could not load Bromcom. Open Sign in from the section menu to try again.';
                  });
                },
                shouldOverrideUrlLoading: (_, action) async =>
                    action.request.url?.scheme == 'https'
                    ? NavigationActionPolicy.ALLOW
                    : NavigationActionPolicy.CANCEL,
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: busy ? null : () => scrape(),
                  icon: const Icon(Icons.download_rounded),
                  label: Text(
                    busy
                        ? 'Reading portal…'
                        : homeworkOpen
                        ? 'Scrape homework'
                        : widget.repeatWeeks > 1
                        ? 'Scrape ${ScheduleRotation.label(captured.length)}'
                        : 'Scrape visible timetable or homework',
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
