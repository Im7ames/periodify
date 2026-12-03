import 'dart:async';
import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'account.dart';
import 'homework.dart';
import 'model.dart';
import 'period_editor.dart';
import 'periods.dart';
import 'portal.dart';
import 'timetable_layout.dart';
import 'updates.dart';
import 'windows_title_bar.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (usesWindowsTitleBar) await configureWindowsTitleBar();
  runApp(const PeriodifyApp(autoUpdateChecks: true));
}

const _destinations = [
  (label: 'Timetable', icon: Icons.calendar_view_day_outlined),
  (label: 'Watch', icon: Icons.watch_outlined),
  (label: 'Settings', icon: Icons.tune),
  (label: 'Homework', icon: Icons.assignment_outlined),
];

enum _SettingsPage { appearance, timetable, homework, data, account, updates }

class PeriodifyApp extends StatefulWidget {
  const PeriodifyApp({super.key, this.autoUpdateChecks = false});
  final bool autoUpdateChecks;
  @override
  State<PeriodifyApp> createState() => _AppState();
}

class _AppState extends State<PeriodifyApp> {
  ThemeMode mode = ThemeMode.system;
  ThemeData theme(Brightness b) => ThemeData(
    useMaterial3: true,
    brightness: b,
    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xff426c54),
      brightness: b,
    ),
    scaffoldBackgroundColor: b == Brightness.dark
        ? const Color(0xff101915)
        : const Color(0xfff3f7f4),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      scrolledUnderElevation: 0,
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 52),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
      ),
    ),
  );
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'Periodify',
    theme: theme(Brightness.light),
    darkTheme: theme(Brightness.dark),
    themeMode: mode,
    home: Home(
      mode: mode,
      onTheme: (m) => setState(() => mode = m),
      autoUpdateChecks: widget.autoUpdateChecks,
    ),
  );
}

class Home extends StatefulWidget {
  const Home({
    super.key,
    required this.mode,
    required this.onTheme,
    required this.autoUpdateChecks,
  });
  final ThemeMode mode;
  final ValueChanged<ThemeMode> onTheme;
  final bool autoUpdateChecks;
  @override
  State<Home> createState() => _HomeState();
}

class _PeriodifyMark extends StatelessWidget {
  const _PeriodifyMark({this.label});

  final String? label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).brightness.name;
    return Image.asset(
      'brand/icons/periodify-$theme.png',
      width: 28,
      height: 28,
      semanticLabel: label,
      excludeFromSemantics: label == null,
      gaplessPlayback: true,
    );
  }
}

class _HomeState extends State<Home> {
  Snapshot? snapshot;
  bool loading = true, busy = false;
  int page = 0;
  int repeatWeeks = 0;
  _SettingsPage? settingsPage;
  static const accountClient = AccountClient();
  AccountSession? account;
  bool syncing = false, syncConflict = false;
  String? syncStatus;
  Timer? accountTimer;
  static const updateService = UpdateService();
  AppUpdate? availableUpdate;
  String? updateStatus;
  bool checkingUpdate = false, installingUpdate = false;
  Timer? updateTimer;
  DateTime selected = DateUtils.dateOnly(DateTime.now());
  final scroll = ScrollController();
  TimetableLayout timetableLayout = TimetableLayout.cards;
  bool homeworkDetailsAsPage = false;
  bool refreshingHomework = false;
  String? homeworkRefreshError;
  Timer? layoutClock;
  List<SchedulePeriod> periods = [];
  String watchStatus = 'Ready when your watch is';
  static const watch = MethodChannel('com.im7ames.periodify/watch');
  static const timetableWidget = MethodChannel(
    'com.im7ames.periodify/timetableWidget',
  );
  bool get android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  bool get nativePortal =>
      !kIsWeb &&
      {
        TargetPlatform.android,
        TargetPlatform.linux,
        TargetPlatform.windows,
        TargetPlatform.macOS,
      }.contains(defaultTargetPlatform);
  @override
  void initState() {
    super.initState();
    if (android) {
      timetableWidget.setMethodCallHandler((call) async {
        if (call.method == 'openToday' && mounted) {
          goToToday();
          if (scroll.hasClients) scroll.jumpTo(0);
        }
      });
    }
    unawaited(restore().then((_) => restoreAccount()));
    if (widget.autoUpdateChecks) {
      unawaited(checkUpdate());
      updateTimer = Timer.periodic(
        const Duration(minutes: 30),
        (_) => unawaited(checkUpdate()),
      );
    }
  }

  @override
  void dispose() {
    if (android) timetableWidget.setMethodCallHandler(null);
    accountTimer?.cancel();
    updateTimer?.cancel();
    layoutClock?.cancel();
    scroll.dispose();
    super.dispose();
  }

  Future<void> checkUpdate({bool manual = false}) async {
    if (checkingUpdate || installingUpdate) return;
    setState(() {
      checkingUpdate = true;
      if (manual) updateStatus = 'Checking for updates…';
    });
    try {
      final offer = await updateService.check();
      if (mounted) {
        setState(() {
          availableUpdate = offer;
          updateStatus = offer == null
              ? 'You’re up to date.'
              : 'Periodify ${offer.version} is available.';
        });
      }
    } catch (_) {
      if (mounted && manual) {
        setState(
          () => updateStatus = 'Could not check for updates. Try again later.',
        );
      }
    } finally {
      if (mounted) setState(() => checkingUpdate = false);
    }
  }

  Future<void> installUpdate() async {
    final offer = availableUpdate;
    if (offer == null || installingUpdate || busy || syncing) return;
    setState(() {
      installingUpdate = true;
      updateStatus = kIsWeb
          ? 'Reloading…'
          : 'Downloading and verifying the update…';
    });
    try {
      await offer.install();
      if (mounted) {
        setState(
          () => updateStatus =
              'Follow the installer prompts, then reopen Periodify.',
        );
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => updateStatus =
              error is PlatformException && error.code == 'INSTALL_PERMISSION'
              ? 'Allow Periodify to install apps in Android Settings, then try again.'
              : 'Could not install the update. Try again or download the installer from GitHub.',
        );
      }
    } finally {
      if (mounted) setState(() => installingUpdate = false);
    }
  }

  Widget updateCard({required bool showCheck}) {
    final offer = availableUpdate;
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(updateStatus ?? 'Check for a new version of Periodify.'),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (offer != null)
                FilledButton.icon(
                  onPressed: installingUpdate || busy || syncing
                      ? null
                      : installUpdate,
                  icon: const Icon(Icons.system_update_alt),
                  label: Text(offer.action),
                ),
              if (showCheck)
                OutlinedButton(
                  onPressed: checkingUpdate || installingUpdate
                      ? null
                      : () => checkUpdate(manual: true),
                  child: const Text('Check for updates'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  void notice(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> restore() async {
    try {
      final p = await SharedPreferences.getInstance();
      if (!mounted) return;
      final raw = p.getString('snapshot');
      if (raw != null) snapshot = Snapshot.decode(raw);
      final savedRepeat = p.getInt('repeatWeeks') ?? 0;
      timetableLayout = TimetableLayout.fromName(
        p.getString('timetableLayout'),
      );
      homeworkDetailsAsPage = p.getBool('homeworkDetailsAsPage') ?? false;
      refreshFocusClock();
      repeatWeeks =
          snapshot?.rotation?.weeks ??
          (savedRepeat >= 0 && savedRepeat <= ScheduleRotation.maxWeeks
              ? savedRepeat
              : 0);
      final savedPeriods = p.getString('periods');
      final legacyBells = p.getString('bells');
      periods = SchedulePeriod.decode(
        savedPeriods == null ? null : jsonDecode(savedPeriods),
        legacyBells: savedPeriods == null && legacyBells != null
            ? jsonDecode(legacyBells)
            : null,
      );
      final t = p.getInt('theme');
      if (t != null && t >= 0 && t < 3) widget.onTheme(ThemeMode.values[t]);
    } catch (_) {
      if (mounted) {
        notice('Could not read saved data. Import or scrape a new snapshot.');
      }
    }
    if (mounted && android) unawaited(restoreAndroidWidgets());
    if (mounted) setState(() => loading = false);
  }

  Future<void> save(
    Snapshot result, {
    bool homeworkOnly = false,
    bool announce = true,
  }) async {
    setState(() => busy = true);
    try {
      final p = await SharedPreferences.getInstance();
      if (!homeworkOnly && result.rotation == null && repeatWeeks > 0) {
        result = result.withRotation(
          ScheduleRotation(repeatWeeks, result.teachingWeek),
        );
      }
      if (!await p.setString('snapshot', result.encode())) {
        throw StateError('Storage failed');
      }
      if (!mounted) return;
      setState(() {
        snapshot = result;
        if (!homeworkOnly) {
          repeatWeeks = result.rotation?.weeks ?? 0;
          selected = result.teachingWeek;
        }
      });
      if (announce) notice('Saved on this device. Available offline.');
      if (android) await syncWatch();
    } catch (_) {
      if (mounted) notice('Could not save this snapshot.');
    } finally {
      if (mounted) {
        setState(() => busy = false);
        unawaited(syncNow());
      }
    }
  }

  Future<void> connect({bool homeworkOnly = false}) async {
    if (busy || syncing) return;
    if (kIsWeb) {
      final section = homeworkOnly ? 'Homework' : 'Timetable';
      final openImport = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text('Scrape ${section.toLowerCase()} on the web'),
          content: const SingleChildScrollView(
            child: Text(
              'Install the Periodify extension in Chrome or Edge once. Open the Bromcom table, click Scrape in the extension, then import the downloaded capture here. For a rotating timetable, capture and import each week in order.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => launchUrl(Uri.base.resolve('extension/')),
              child: const Text('Extension setup'),
            ),
            TextButton(
              onPressed: () =>
                  launchUrl(Uri.https('www.bromcomvle.com', '/$section')),
              child: const Text('Open Bromcom'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Import capture'),
            ),
          ],
        ),
      );
      if (openImport == true && mounted) await importData();
      return;
    }
    if (!nativePortal) {
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Bring your timetable with you'),
          content: const Text(
            'Scrape in the Periodify app on Android or desktop, then import a snapshot here. Browser security keeps your Bromcom session separate from this website.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Got it'),
            ),
          ],
        ),
      );
      return;
    }
    final previous = snapshot;
    setState(() {
      busy = true;
      if (homeworkOnly) homeworkRefreshError = null;
    });
    Snapshot? result;
    try {
      result = await Navigator.push<Snapshot>(
        context,
        MaterialPageRoute(
          builder: (_) => PortalPage(
            previous: previous,
            repeatWeeks: homeworkOnly ? 0 : repeatWeeks,
            homeworkOnly: homeworkOnly,
          ),
        ),
      );
    } finally {
      if (mounted && result == null) setState(() => busy = false);
    }
    if (result != null && mounted) {
      await save(
        result,
        homeworkOnly: homeworkOnly || result.homeworkAt != previous?.homeworkAt,
      );
    }
  }

  Future<void> refreshHomework() async {
    if (busy || syncing) return;
    if (kIsWeb) {
      final import = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Auto scrape homework on the web'),
          scrollable: true,
          content: const Text(
            'Open the Periodify extension in Chrome or Edge and press Auto scrape homework. It uses your Bromcom sign-in in that browser. Then import the downloaded capture here.',
          ),
          actions: [
            TextButton(
              onPressed: () => launchUrl(Uri.base.resolve('extension/')),
              child: const Text('Extension setup'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Import capture'),
            ),
          ],
        ),
      );
      if (import == true && mounted) await importData();
      return;
    }
    setState(() {
      busy = true;
      refreshingHomework = true;
      homeworkRefreshError = null;
    });
    Snapshot? updated;
    try {
      updated = await autoScrapeHomework(snapshot);
    } on Exception catch (error) {
      if (mounted) {
        setState(() {
          homeworkRefreshError = error is FormatException ? error.message : 'Could not refresh homework. Open Scrape homework to check your Bromcom sign-in.';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          refreshingHomework = false;
          if (updated == null) busy = false;
        });
      }
    }
    if (mounted && updated != null) {
      await save(updated, homeworkOnly: true, announce: false);
    }
  }

  Future<void> importData() async {
    if (busy || syncing) return;
    try {
      final f = await openFile(
        acceptedTypeGroups: [
          const XTypeGroup(label: 'Periodify snapshot', extensions: ['json']),
        ],
      );
      if (f == null) return;
      if (await f.length() > 2000000) throw const FormatException();
      final raw = await f.readAsString();
      if (!mounted || busy || syncing) return;
      final payload = jsonDecode(raw);
      if (payload is Map<String, dynamic> &&
          payload['format'] == 'periodify-bromcom') {
        final imported = importPortalCapture(payload, snapshot, repeatWeeks);
        await save(imported.snapshot, homeworkOnly: imported.homeworkOnly);
        return;
      }
      final data = Snapshot.decode(raw);
      if (data.lessons.isEmpty && data.homeworkAt == null) {
        throw const FormatException();
      }
      if (mounted) await save(data);
    } catch (_) {
      if (mounted) {
        notice('Not a valid Periodify snapshot. Nothing was replaced.');
      }
    }
  }

  Future<void> exportData() async {
    if (snapshot == null) return;
    try {
      if (android) {
        await watch.invokeMethod<void>('export', snapshot!.encode());
        return;
      }
      final f = XFile.fromData(
        Uint8List.fromList(utf8.encode(snapshot!.encode())),
        mimeType: 'application/json',
        name: 'periodify.json',
      );
      if (kIsWeb) {
        await f.saveTo('periodify.json');
      } else {
        final location = await getSaveLocation(suggestedName: 'periodify.json');
        if (location != null) await f.saveTo(location.path);
      }
    } catch (_) {
      if (mounted) notice('Export is unavailable on this device.');
    }
  }

  String androidSchedulePayload(
    Snapshot current, {
    bool includeHomework = false,
  }) {
    final linked = {
      for (final label in scrapedPeriodLabels) label: ?periodFor(label),
    };
    final payload = <String, Object?>{
      'schema': 1,
      'scrapedAt': current.scrapedAt.toUtc().toIso8601String(),
      if (current.rotation case final rotation?) 'rotation': rotation.toJson(),
      'bells': {
        for (final entry in linked.entries) entry.key: entry.value.timeRange,
      },
      'periodNames': {
        for (final entry in linked.entries)
          if (entry.value.name != entry.key) entry.key: entry.value.name,
      },
      'lessons': [
        for (final lesson in current.lessons)
          {
            'date': lesson.date,
            'period': lesson.period,
            'subject': lesson.subject,
            'room': lesson.room,
            'color': ?lesson.color,
          },
      ],
    };
    if (includeHomework) {
      final items = [
        for (final task in current.homework)
          Map<String, String>.of(task)..remove('description'),
      ];
      for (final (index, task) in current.homework.indexed) {
        if (task['description']?.isNotEmpty == true) {
          items[index]['descriptionOnPhone'] = 'true';
        }
      }
      payload['homework'] = items;
      // Preserve the schedule and homework list if the watch transfer is full.
      var remaining = 90000 - utf8.encode(jsonEncode(payload)).length;
      for (final (index, task) in current.homework.indexed) {
        if (task['description'] case final description?
            when description.isNotEmpty) {
          final metadata = items[index];
          final full = {...metadata, 'description': description}
            ..remove('descriptionOnPhone');
          final extra =
              utf8.encode(jsonEncode(full)).length -
              utf8.encode(jsonEncode(metadata)).length;
          if (extra <= remaining) {
            items[index] = full;
            remaining -= extra;
          }
        }
      }
    }
    return jsonEncode(payload);
  }

  Future<void> restoreAndroidWidgets() async {
    final current = snapshot;
    try {
      await timetableWidget.invokeMethod<void>(
        'save',
        current == null ? '' : androidSchedulePayload(current),
      );
    } on PlatformException catch (error) {
      debugPrint('Could not refresh timetable widgets: ${error.code}');
    } on MissingPluginException {
      // A Flutter development build may still have the previous Android host.
    }
  }

  Future<void> syncWatch() async {
    final current = snapshot;
    if (!android || current == null) return;
    try {
      await watch.invokeMethod<void>(
        'sync',
        androidSchedulePayload(current, includeHomework: true),
      );
      if (mounted) setState(() => watchStatus = 'Queued for your paired watch');
    } catch (_) {
      if (mounted) {
        setState(
          () => watchStatus =
              'Sync failed. Check Google Play services and try again.',
        );
      }
    }
  }

  List<String> get scrapedPeriodLabels =>
      ({...?snapshot?.lessons.map((lesson) => lesson.period)}.toList()..sort());

  SchedulePeriod? periodFor(String label) {
    final exact = periods
        .where((period) => period.bromcomLabel == label)
        .firstOrNull;
    final key = SchedulePeriod.matchKey(label);
    return exact ??
        periods
            .where(
              (period) => SchedulePeriod.matchKey(period.bromcomLabel) == key,
            )
            .firstOrNull;
  }

  Future<void> storePeriods(List<SchedulePeriod> value) async {
    final p = await SharedPreferences.getInstance();
    if (!await p.setString(
      'periods',
      jsonEncode(value.map((period) => period.toJson()).toList()),
    )) {
      throw StateError('Could not save periods');
    }
    if (mounted) setState(() => periods = value);
    if (android) await syncWatch();
  }

  Future<void> editPeriod({SchedulePeriod? original, String? suggested}) async {
    if (busy || syncing) return;
    setState(() => busy = true);
    try {
      final edited = await showDialog<SchedulePeriod>(
        context: context,
        builder: (_) => PeriodEditor(
          period: original,
          suggestedLabel: suggested,
          scrapedLabels: scrapedPeriodLabels,
          labelInUse: (label) =>
              SchedulePeriod.matchKey(label) !=
                  SchedulePeriod.matchKey(original?.bromcomLabel ?? '') &&
              periodFor(label) != null,
        ),
      );
      if (edited == null || !mounted) return;
      await storePeriods([
        for (final period in periods)
          if (period == original) edited else period,
        if (original == null) edited,
      ]);
    } catch (_) {
      if (mounted) notice('Could not save the period.');
    } finally {
      if (mounted) {
        setState(() => busy = false);
        unawaited(syncNow());
      }
    }
  }

  Future<void> removePeriod(SchedulePeriod period) async {
    if (busy || syncing) return;
    setState(() => busy = true);
    try {
      final accepted = await confirmAccountAction(
        'Remove ${period.name}?',
        'This removes the period and its times from your schedule.',
        'Remove',
      );
      if (!accepted || !mounted) return;
      await storePeriods(periods.where((entry) => entry != period).toList());
    } catch (_) {
      if (mounted) notice('Could not remove the period.');
    } finally {
      if (mounted) {
        setState(() => busy = false);
        unawaited(syncNow());
      }
    }
  }

  Future<void> setTheme(ThemeMode m) async {
    widget.onTheme(m);
    final p = await SharedPreferences.getInstance();
    await p.setInt('theme', m.index);
    unawaited(syncNow());
  }

  Future<AccountData> localAccountData() async {
    final p = await SharedPreferences.getInstance();
    return AccountData(
      snapshot,
      periods,
      repeatWeeks,
      p.getInt('theme') ?? widget.mode.index,
    );
  }

  Future<void> restoreAccount() async {
    if (!mounted || AccountClient.endpoint == null) return;
    try {
      final session = await AccountSession.restore();
      if (!mounted || session == null) return;
      setState(() => account = session);
      scheduleAccountSync();
      await syncNow();
    } catch (_) {
      if (mounted) {
        setState(
          () => syncStatus =
              'Could not open secure account storage on this device.',
        );
      }
    }
  }

  void scheduleAccountSync() {
    accountTimer?.cancel();
    accountTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => unawaited(syncNow()),
    );
  }

  Future<void> accountOperation(Future<void> Function() run) async {
    if (syncing || busy || installingUpdate) return;
    setState(() {
      syncing = true;
      syncStatus = 'Syncing…';
    });
    try {
      await run();
    } catch (error) {
      if (mounted) {
        setState(
          () => syncStatus = error is AccountError
              ? error.message
              : 'Could not sync. Check your connection or try again.',
        );
      }
    } finally {
      if (mounted) setState(() => syncing = false);
    }
  }

  Future<void> updateAccount(AccountSession session) async {
    await session.save();
    if (!mounted) return;
    setState(() {
      account = session;
      syncStatus = 'Synced';
      syncConflict = false;
    });
  }

  Future<void> applyAccountData(AccountData remote) async {
    final p = await SharedPreferences.getInstance();
    final saved = remote.snapshot;
    final writes = await Future.wait([
      saved == null
          ? p.remove('snapshot')
          : p.setString('snapshot', saved.encode()),
      p.setString(
        'periods',
        jsonEncode(remote.periods.map((period) => period.toJson()).toList()),
      ),
      p.setInt('repeatWeeks', remote.repeatWeeks),
      p.setInt('theme', remote.theme),
    ]);
    if (writes.contains(false)) {
      throw const AccountError('Could not save account data on this device.');
    }
    if (!mounted) return;
    widget.onTheme(ThemeMode.values[remote.theme]);
    setState(() {
      snapshot = saved;
      periods = remote.periods;
      repeatWeeks = remote.repeatWeeks;
    });
    if (android) {
      if (saved == null) {
        try {
          await watch.invokeMethod<void>('clear');
        } catch (_) {
          if (mounted) {
            notice('Synced the phone. The watch could not be reached.');
          }
        }
      } else {
        await syncWatch();
      }
    }
  }

  Future<void> syncNow({
    bool keepDevice = false,
    bool useAccount = false,
  }) async {
    final session = account;
    if (session == null || (syncConflict && !keepDevice && !useAccount)) return;
    await accountOperation(() async {
      final remote = await accountClient.read(session.code);
      if (remote == null) {
        throw const AccountError(
          'The cloud account no longer exists. Sign out to keep using this device.',
        );
      }
      if (!mounted) return;
      final local = await localAccountData();
      final fingerprint = await local.fingerprint;
      final localChanged = fingerprint != session.fingerprint;
      final remoteChanged = remote.revision != session.revision;
      if (remoteChanged && localChanged && !keepDevice && !useAccount) {
        if (await remote.data.fingerprint == fingerprint) {
          await updateAccount(
            AccountSession(session.code, remote.revision, fingerprint),
          );
          return;
        }
        if (mounted) {
          setState(() {
            syncConflict = true;
            syncStatus = 'This device and the account both changed. Choose which data to keep.';
          });
        }
        return;
      }
      if (useAccount || (remoteChanged && !keepDevice)) {
        if (busy || !mounted) return;
        await applyAccountData(remote.data);
        await updateAccount(
          AccountSession(
            session.code,
            remote.revision,
            await remote.data.fingerprint,
          ),
        );
      } else if (localChanged || keepDevice) {
        await updateAccount(
          await accountClient.write(
            session.code,
            local,
            revision: remote.revision,
          ),
        );
      } else if (mounted) {
        setState(() => syncStatus = 'Synced');
      }
    });
  }

  Future<void> createAccount() async {
    await accountOperation(() async {
      final code = AccountClient.createCode();
      final session = await accountClient.write(code, await localAccountData());
      await updateAccount(session);
      if (!mounted) return;
      scheduleAccountSync();
      await showAccountCode(session);
    });
  }

  Future<void> showAccountCode(AccountSession session) => showDialog<void>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('Your sync code'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Save this code somewhere private. Enter it on any device you want to sync. Anyone with the code can access the account.',
          ),
          const SizedBox(height: 16),
          SelectableText(session.code),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('Done'),
        ),
        FilledButton(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: session.code));
            if (dialog.mounted) Navigator.pop(dialog);
          },
          child: const Text('Copy code'),
        ),
      ],
    ),
  );

  Future<void> signIn() async {
    var code = '';
    final submitted = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Sign in to Periodify'),
        content: TextField(
          autofocus: true,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          onChanged: (value) => code = value.trim(),
          onSubmitted: (_) => Navigator.pop(dialog, code),
          decoration: const InputDecoration(labelText: 'Sync code'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, code),
            child: const Text('Sign in'),
          ),
        ],
      ),
    );
    if (submitted == null || !mounted) return;
    await accountOperation(() async {
      final remote = await accountClient.read(submitted);
      if (remote == null) {
        throw const AccountError('No account matches that sync code.');
      }
      if (!mounted) return;
      if (snapshot != null || periods.isNotEmpty) {
        final approved = await confirmAccountAction(
          'Use account data?',
          'Signing in will replace the timetable, homework, and preferences saved on this device with the account copy.',
          'Use account data',
        );
        if (!approved || !mounted) {
          if (mounted) setState(() => syncStatus = null);
          return;
        }
      }
      await applyAccountData(remote.data);
      await updateAccount(
        AccountSession(
          submitted,
          remote.revision,
          await remote.data.fingerprint,
        ),
      );
      if (mounted) scheduleAccountSync();
    });
  }

  Future<bool> confirmAccountAction(
    String title,
    String body,
    String action,
  ) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> signOut({bool deleteCloud = false}) async {
    final session = account;
    if (session == null) return;
    if (deleteCloud &&
        !await confirmAccountAction(
          'Delete this sync account?',
          'This deletes the account copy from Cloudflare and stops sync on all devices. The copy saved on this device stays available.',
          'Delete account',
        )) {
      return;
    }
    if (!mounted) return;
    await accountOperation(() async {
      if (deleteCloud) await accountClient.delete(session);
      await AccountSession.signOut();
      accountTimer?.cancel();
      if (mounted) {
        setState(() {
          account = null;
          syncStatus = null;
          syncConflict = false;
        });
      }
    });
  }

  Future<void> setRepeatWeeks(int weeks) async {
    if (busy || repeatWeeks == weeks) return;
    setState(() => busy = true);
    try {
      final p = await SharedPreferences.getInstance();
      final current = snapshot;
      final updated = current?.withRotation(
        weeks == 0
            ? null
            : ScheduleRotation(
                weeks,
                current.rotation?.start ?? current.teachingWeek,
              ),
      );
      if (!await p.setInt('repeatWeeks', weeks) ||
          (updated != null &&
              !await p.setString('snapshot', updated.encode()))) {
        throw StateError('Storage failed');
      }
      if (!mounted) return;
      setState(() {
        repeatWeeks = weeks;
        snapshot = updated;
      });
      if (android) await syncWatch();
    } catch (_) {
      if (mounted) notice('Could not save the schedule rotation.');
    } finally {
      if (mounted) {
        setState(() => busy = false);
        unawaited(syncNow());
      }
    }
  }

  void selectPage(int index) => setState(() {
    page = index;
    settingsPage = null;
    if (scroll.hasClients) scroll.jumpTo(0);
  });

  void goToToday() => setState(() {
    page = 0;
    settingsPage = null;
    selected = DateUtils.dateOnly(DateTime.now());
  });

  void refreshFocusClock() {
    layoutClock?.cancel();
    if (timetableLayout == TimetableLayout.focus) {
      layoutClock = Timer.periodic(const Duration(minutes: 1), (_) {
        if (mounted && page == 0) setState(() {});
      });
    }
  }

  Future<void> setTimetableLayout(TimetableLayout layout) async {
    if (timetableLayout == layout) return;
    setState(() => timetableLayout = layout);
    refreshFocusClock();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('timetableLayout', layout.name);
  }

  PreferredSizeWidget windowsTitleBar(BuildContext context) {
    final media = MediaQuery.of(context);
    final showLabels = media.size.width >= 400 + media.textScaler.scale(250);
    final colors = Theme.of(context).colorScheme;

    return WindowsTitleBar(
      title: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _PeriodifyMark(label: showLabels ? null : 'Periodify'),
          if (showLabels) ...[
            const SizedBox(width: 9),
            const Text('Periodify'),
          ],
        ],
      ),
      navigation: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          for (final (index, destination) in _destinations.indexed)
            Tooltip(
              message: showLabels ? '' : destination.label,
              child: Semantics(
                selected: page == index,
                child: TextButton(
                  onPressed: () => selectPage(index),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(40, 36),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: EdgeInsets.symmetric(
                      horizontal: showLabels ? 12 : 8,
                    ),
                    foregroundColor: page == index
                        ? colors.onSecondaryContainer
                        : colors.onSurfaceVariant,
                    backgroundColor: page == index
                        ? colors.secondaryContainer
                        : null,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 7,
                    children: [
                      Icon(destination.icon, size: 18),
                      if (showLabels) Text(destination.label),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 850;
    return Scaffold(
      appBar: usesWindowsTitleBar
          ? windowsTitleBar(context)
          : AppBar(
              title: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const _PeriodifyMark(),
                  const SizedBox(width: 10),
                  const Text(
                    'Periodify',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      letterSpacing: -1,
                    ),
                  ),
                ],
              ),
              actions: [
                IconButton(
                  tooltip: 'Change theme',
                  onPressed: () => setTheme(
                    widget.mode == ThemeMode.dark
                        ? ThemeMode.light
                        : ThemeMode.dark,
                  ),
                  icon: Icon(
                    widget.mode == ThemeMode.dark
                        ? Icons.light_mode_outlined
                        : Icons.dark_mode_outlined,
                  ),
                ),
                const SizedBox(width: 12),
              ],
            ),
      bottomNavigationBar: wide || usesWindowsTitleBar
          ? null
          : NavigationBar(
              selectedIndex: page,
              onDestinationSelected: selectPage,
              destinations: [
                for (final destination in _destinations)
                  NavigationDestination(
                    icon: Icon(destination.icon),
                    label: destination.label,
                  ),
              ],
            ),
      body: SafeArea(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (wide && !usesWindowsTitleBar)
              Padding(
                padding: const EdgeInsets.only(top: 24),
                child: NavigationRail(
                  backgroundColor: Colors.transparent,
                  selectedIndex: page,
                  onDestinationSelected: selectPage,
                  labelType: NavigationRailLabelType.all,
                  destinations: [
                    for (final destination in _destinations)
                      NavigationRailDestination(
                        icon: Icon(destination.icon),
                        label: Text(destination.label),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: loading
                  ? const Center(child: CircularProgressIndicator())
                  : Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1060),
                        child: ListView(
                          controller: scroll,
                          padding: EdgeInsets.all(wide ? 36 : 20),
                          children: [
                            if (availableUpdate != null &&
                                (page != 2 ||
                                    settingsPage != _SettingsPage.updates)) ...[
                              updateCard(showCheck: false),
                              const SizedBox(height: 16),
                            ],
                            ...switch (page) {
                              0 => timetable(),
                              1 => watchPage(),
                              2 => settings(),
                              _ => homeworkPage(),
                            },
                          ],
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> heading(String eyebrow, String title, String subtitle) => [
    Text(
      eyebrow.toUpperCase(),
      style: TextStyle(
        color: Theme.of(context).colorScheme.primary,
        fontWeight: FontWeight.w700,
        letterSpacing: 2,
        fontSize: 12,
      ),
    ),
    const SizedBox(height: 12),
    Text(
      title,
      style: const TextStyle(
        fontSize: 34,
        fontWeight: FontWeight.w700,
        letterSpacing: -1.2,
      ),
    ),
    const SizedBox(height: 8),
    Text(subtitle, style: const TextStyle(fontSize: 16, height: 1.5)),
    const SizedBox(height: 28),
  ];
  Widget panel(Widget child) => Card(
    child: Padding(padding: const EdgeInsets.all(24), child: child),
  );

  List<Widget> timetable() {
    final current = snapshot;
    final lessons = current?.lessonsFor(selected) ?? <Lesson>[];
    final week = weekStart(selected);
    final rotation = current?.rotation;
    return [
      Text(
        'Timetable',
        style: Theme.of(context).textTheme.headlineLarge
            ?.copyWith(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 20),
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          FilledButton.icon(
            onPressed: busy ? null : connect,
            icon: const Icon(Icons.sync),
            label: const Text('Scrape'),
          ),
          OutlinedButton.icon(
            onPressed: busy ? null : importData,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(48, 52),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
            ),
            icon: const Icon(Icons.file_open_outlined),
            label: const Text('Import snapshot'),
          ),
        ],
      ),
      const SizedBox(height: 24),
      if (snapshot == null || snapshot!.lessons.isEmpty)
        panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.calendar_view_day_outlined,
                size: 32,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(height: 16),
              const Text(
                'No timetable saved',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Text(
                nativePortal
                    ? 'Sign in to Bromcom with Microsoft and scrape the week you want to save, or import a snapshot.'
                    : 'Capture a Bromcom timetable with the browser extension or import a saved snapshot.',
                style: const TextStyle(fontSize: 16, height: 1.6),
              ),
            ],
          ),
        )
      else ...[
        Text(
          'Saved ${DateFormat('d MMM, HH:mm').format(snapshot!.scrapedAt.toLocal())} · Updates only when you scrape',
        ),
        if (rotation != null) ...[
          const SizedBox(height: 8),
          Text(
            '${ScheduleRotation.label(rotation.indexFor(selected))} of rotation${current!.hasWeek(selected) ? '' : ' · Repeating timetable'}',
          ),
        ],
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: goToToday,
            icon: const Icon(Icons.today_outlined),
            label: const Text('Today'),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            IconButton(
              tooltip: 'Previous week',
              onPressed: () => setState(
                () => selected = DateTime(
                  selected.year,
                  selected.month,
                  selected.day - 7,
                ),
              ),
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: Text(
                DateFormat('MMMM yyyy').format(selected),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Next week',
              onPressed: () => setState(
                () => selected = DateTime(
                  selected.year,
                  selected.month,
                  selected.day + 7,
                ),
              ),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (timetableLayout == TimetableLayout.week)
          TimetableWeek(
            days: [
              for (var offset = 0; offset < 7; offset++)
                (
                  date: week.add(Duration(days: offset)),
                  lessons: current!.lessonsFor(
                    week.add(Duration(days: offset)),
                  ),
                ),
            ],
            selected: selected,
            onSelect: (date) => setState(() => selected = date),
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: List.generate(7, (i) {
              final d = week.add(Duration(days: i));
              return ChoiceChip(
                selected: dayKey(d) == dayKey(selected),
                onSelected: (_) => setState(() => selected = d),
                label: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text('${DateFormat('E').format(d)} ${d.day}'),
                ),
              );
            }),
          ),
        const SizedBox(height: 24),
        Text(
          DateFormat('EEEE, d MMMM').format(selected),
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 16),
        if (lessons.isEmpty)
          panel(
            const Text(
              'No saved lessons for this day. Scrape this week in Bromcom to check its timetable.',
              style: TextStyle(fontSize: 16, height: 1.5),
            ),
          ),
        TimetableLessons(
          layout: timetableLayout,
          lessons: lessons,
          date: selected,
          periodFor: periodFor,
        ),
      ],
      const SizedBox(height: 32),
      const Text('Independent of Bromcom.', style: TextStyle(fontSize: 13)),
    ];
  }

  List<Widget> homeworkPage() => [
    HomeworkList(
      snapshot: snapshot,
      onScrape: (nativePortal || kIsWeb) && !busy && !syncing
          ? () => connect(homeworkOnly: true)
          : null,
      onAutoScrape: (nativePortal || kIsWeb) && !busy && !syncing
          ? refreshHomework
          : null,
      detailsAsPage: homeworkDetailsAsPage,
      refreshing: refreshingHomework,
      refreshError: homeworkRefreshError,
      onCompleted: busy || syncing
          ? null
          : (index, value) async {
              final current = snapshot;
              if (current == null) return;
              await save(
                current.completeHomework(index, value),
                homeworkOnly: true,
                announce: false,
              );
            },
    ),
  ];

  List<Widget> watchPage() => [
    ...heading(
      'A glance is enough',
      'Your next room. On your wrist.',
      'Sync your saved timetable from Android to a paired Wear OS watch.',
    ),
    panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.watch_rounded, size: 60),
          const SizedBox(height: 24),
          Text(
            watchStatus,
            style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 12),
          const Text(
            'Install Periodify on both devices. Keep Bluetooth and Google Play services available. Saved snapshots are transferred through the Wear OS Data Layer.',
            style: TextStyle(fontSize: 16, height: 1.6),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: android && snapshot != null ? syncWatch : null,
            icon: const Icon(Icons.sync),
            label: const Text('Sync saved timetable'),
          ),
          if (!android)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text('Watch sync is available from the Android app.'),
            ),
          const SizedBox(height: 12),
          const Text(
            'The watch never scrapes Bromcom. It displays your last saved snapshot.',
          ),
        ],
      ),
    ),
  ];
  List<Widget> settings() {
    final pages = <_SettingsPage, (String, String, IconData)>{
      _SettingsPage.appearance: (
        'Appearance',
        'Theme and timetable layout',
        Icons.palette_outlined,
      ),
      _SettingsPage.timetable: (
        'Timetable',
        'Schedule rotation and periods',
        Icons.calendar_view_week_outlined,
      ),
      _SettingsPage.homework: (
        'Homework',
        'Choose how assignments open',
        Icons.assignment_outlined,
      ),
      _SettingsPage.data: (
        'Data',
        'Import, export and clear snapshots',
        Icons.storage_outlined,
      ),
      _SettingsPage.account: (
        'Account',
        'Sync timetable, homework and preferences',
        Icons.account_circle_outlined,
      ),
      _SettingsPage.updates: (
        'Updates',
        'Check for a new version',
        Icons.system_update_alt,
      ),
    };
    final section = settingsPage;
    return [
      if (section != null)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(() => settingsPage = null),
            icon: const Icon(Icons.arrow_back, size: 18),
            label: const Text('Settings'),
          ),
        ),
      Text(
        section == null ? 'Settings' : pages[section]!.$1,
        style: Theme.of(context).textTheme.headlineLarge
            ?.copyWith(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 20),
      ...switch (section) {
        null => [
          for (final entry in pages.entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                child: ListTile(
                  leading: Icon(entry.value.$3),
                  title: Text(entry.value.$1),
                  subtitle: Text(entry.value.$2),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => setState(() => settingsPage = entry.key),
                ),
              ),
            ),
        ],
        _SettingsPage.appearance => [
          panel(
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final theme in ThemeMode.values)
                  ChoiceChip(
                    label: Text(theme.name),
                    selected: widget.mode == theme,
                    onSelected: (_) => setTheme(theme),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Text(
            'Timetable layout',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          TimetableLayoutPicker(
            selected: timetableLayout,
            onChanged: setTimetableLayout,
          ),
        ],
        _SettingsPage.timetable => timetableSettings(),
        _SettingsPage.homework => [
          panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Assignment details',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (label, fullPage) in [
                      ('Modal', false),
                      ('Full page', true),
                    ])
                      ChoiceChip(
                        label: Text(label),
                        selected: homeworkDetailsAsPage == fullPage,
                        onSelected: (selected) async {
                          if (!selected) return;
                          setState(() => homeworkDetailsAsPage = fullPage);
                          final preferences =
                              await SharedPreferences.getInstance();
                          await preferences.setBool(
                            'homeworkDetailsAsPage',
                            fullPage,
                          );
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
        _SettingsPage.data => dataSettings(),
        _SettingsPage.account => [accountSettings()],
        _SettingsPage.updates => [updateCard(showCheck: true)],
      },
    ];
  }

  Widget accountSettings() {
    final session = account;
    final available = AccountClient.endpoint != null;
    final canAct = available && !syncing && !busy;
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            available
                ? 'Sync your timetable, homework and settings across devices. Periodify encrypts the data on your device before uploading it.'
                : 'Account sync is unavailable in this build.',
          ),
          if (syncStatus case final status?) ...[
            const SizedBox(height: 12),
            Text(status, style: const TextStyle(fontWeight: FontWeight.w600)),
          ],
          const SizedBox(height: 20),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: session == null
                ? [
                    FilledButton(
                      onPressed: canAct ? createAccount : null,
                      child: const Text('Create sync account'),
                    ),
                    OutlinedButton(
                      onPressed: canAct ? signIn : null,
                      child: const Text('Sign in'),
                    ),
                  ]
                : [
                    if (syncConflict) ...[
                      FilledButton(
                        onPressed: canAct
                            ? () => syncNow(useAccount: true)
                            : null,
                        child: const Text('Use account data'),
                      ),
                      OutlinedButton(
                        onPressed: canAct
                            ? () => syncNow(keepDevice: true)
                            : null,
                        child: const Text('Keep this device’s data'),
                      ),
                    ] else
                      FilledButton(
                        onPressed: canAct ? syncNow : null,
                        child: const Text('Sync now'),
                      ),
                    OutlinedButton(
                      onPressed: canAct ? () => showAccountCode(session) : null,
                      child: const Text('Show sync code'),
                    ),
                    TextButton(
                      onPressed: canAct ? signOut : null,
                      child: const Text('Sign out'),
                    ),
                    TextButton(
                      onPressed: canAct
                          ? () => signOut(deleteCloud: true)
                          : null,
                      child: const Text('Delete account'),
                    ),
                  ],
          ),
        ],
      ),
    );
  }

  List<Widget> timetableSettings() => [
    panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DropdownButtonFormField<int>(
            initialValue: repeatWeeks,
            decoration: const InputDecoration(labelText: 'Schedule rotation'),
            isExpanded: true,
            items: [
              const DropdownMenuItem(value: 0, child: Text('No repeat')),
              for (var weeks = 1; weeks <= ScheduleRotation.maxWeeks; weeks++)
                DropdownMenuItem(
                  value: weeks,
                  child: Text('Every $weeks ${weeks == 1 ? 'week' : 'weeks'}'),
                ),
            ],
            onChanged: busy
                ? null
                : (weeks) {
                    if (weeks != null) setRepeatWeeks(weeks);
                  },
          ),
          const SizedBox(height: 12),
          Text(
            repeatWeeks > 0
                ? 'Scrape $repeatWeeks ${repeatWeeks == 1 ? 'teaching week' : 'consecutive teaching weeks'} in one session to set your rotation.'
                : 'Show lessons on the dates you saved from Bromcom.',
          ),
        ],
      ),
    ),
    const SizedBox(height: 16),
    periodSettings(),
  ];

  Widget periodSettings() {
    final available = !busy && !syncing;
    final ordered = [...periods]..sort((a, b) => a.start.compareTo(b.start));
    final unmatched = scrapedPeriodLabels.where(
      (label) => periodFor(label) == null,
    );
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Periods',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          const Text(
            'Add your school’s periods. Link each one to its Bromcom label to show the name and times on your timetable and watch.',
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: available ? () => editPeriod() : null,
            icon: const Icon(Icons.add),
            label: const Text('Add period'),
          ),
          for (final period in ordered)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.schedule),
              title: Text(period.name),
              subtitle: Text(
                '${SchedulePeriod.clockTime(period.start)}–${SchedulePeriod.clockTime(period.end)} · Bromcom ${period.bromcomLabel}',
              ),
              onTap: available ? () => editPeriod(original: period) : null,
              trailing: IconButton(
                tooltip: 'Remove ${period.name}',
                icon: const Icon(Icons.delete_outline),
                onPressed: available ? () => removePeriod(period) : null,
              ),
            ),
          if (unmatched.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Text('Labels from your timetable'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final label in unmatched)
                  ActionChip(
                    avatar: const Icon(Icons.add, size: 16),
                    label: Text(label),
                    onPressed: available
                        ? () => editPeriod(suggested: label)
                        : null,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> dataSettings() => [
    panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Your snapshot',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 12),
          const Text(
            'Exported files contain your timetable. Share them only with devices and people you trust.',
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              OutlinedButton.icon(
                onPressed: busy ? null : importData,
                icon: const Icon(Icons.file_open_outlined),
                label: const Text('Import'),
              ),
              OutlinedButton.icon(
                onPressed: snapshot == null ? null : exportData,
                icon: const Icon(Icons.ios_share),
                label: const Text('Export'),
              ),
              TextButton(
                onPressed: snapshot == null ? null : clearData,
                child: const Text('Clear data'),
              ),
            ],
          ),
        ],
      ),
    ),
  ];
  Future<void> clearData() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Clear saved timetable?'),
        content: Text(
          account == null
              ? 'Remove the saved timetable and homework from this device and its paired watch?'
              : 'Remove the saved timetable and homework from your synced devices and paired watch?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final p = await SharedPreferences.getInstance();
    await p.remove('snapshot');
    if (android) {
      try {
        await watch.invokeMethod<void>('clear');
      } catch (_) {
        if (mounted) {
          notice('Phone cleared. Reconnect your watch and clear its copy.');
        }
      }
    }
    if (mounted) {
      setState(() => snapshot = null);
      unawaited(syncNow());
    }
  }
}
