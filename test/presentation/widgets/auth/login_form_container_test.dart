import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/auth_provider.dart';
import 'package:nai_launcher/presentation/providers/guest_session_provider.dart';
import 'package:nai_launcher/presentation/widgets/auth/auth_mode_switcher.dart';
import 'package:nai_launcher/presentation/widgets/auth/login_form_container.dart';
import 'package:nai_launcher/presentation/widgets/auth/entry_controls.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAuthNotifier extends AuthNotifier {
  @override
  AuthState build() => const AuthState(status: AuthStatus.unauthenticated);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('API Token is recommended, first, and selected by default', (
    tester,
  ) async {
    await _pumpLoginForm(tester, const Locale('zh'));

    final l10n = AppLocalizations.of(
      tester.element(find.byKey(const Key('auth_mode_switcher'))),
    )!;

    expect(find.byKey(const Key('token_form')), findsOneWidget);
    expect(find.byTooltip(l10n.auth_tokenLoginRecommended), findsOneWidget);
    expect(find.text(l10n.auth_recommended), findsOneWidget);
    _expectSingleRowInTokenFirstOrder(tester);
  });

  testWidgets('guest entry changes only the in-memory guest session', (
    tester,
  ) async {
    await _pumpLoginForm(tester, const Locale('zh'));

    expect(find.byKey(const Key('auth_guest_entry')), findsOneWidget);
    expect(tester.element(find.byType(LoginFormContainer)), isNotNull);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(LoginFormContainer)),
    );
    expect(container.read(guestSessionNotifierProvider), isFalse);

    await tester.tap(find.byKey(const Key('auth_guest_entry')));
    await tester.pump();

    expect(container.read(guestSessionNotifierProvider), isTrue);
  });

  testWidgets('guest entry stays hidden in add-account reuse contexts', (
    tester,
  ) async {
    // 添加账号对话框复用裸容器：不显示游客入口，已登录用户不该看到逃生门。
    await _pumpLoginForm(tester, const Locale('zh'), showGuestEntry: false);

    expect(find.byKey(const Key('auth_guest_entry')), findsNothing);
  });

  testWidgets('Get Token opens the NovelAI image page in the browser', (
    tester,
  ) async {
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    final launched = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      if (call.method == 'canLaunch') return true;
      if (call.method == 'launch') {
        final arguments = call.arguments as Map<Object?, Object?>;
        launched.add(arguments['url'] as String);
        expect(arguments['useWebView'], isFalse);
        return true;
      }
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    await _pumpLoginForm(tester, const Locale('zh'), showGuestEntry: false);

    final l10n = AppLocalizations.of(
      tester.element(find.byType(LoginFormContainer)),
    )!;
    expect(find.byTooltip(l10n.auth_tokenGuide), findsOneWidget);
    await tester.tap(find.text(l10n.auth_getToken));
    await tester.pump();

    expect(launched, ['https://novelai.net/image']);
  });

  testWidgets('email and password mode is enabled and opens its form', (
    tester,
  ) async {
    await _pumpLoginForm(tester, const Locale('zh'));

    await tester.tap(find.byKey(const Key('auth_mode_credentials')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('credentials_form')), findsOneWidget);
    expect(find.byType(EntryTextField), findsNWidgets(2));

    final l10n = AppLocalizations.of(
      tester.element(find.byKey(const Key('credentials_form'))),
    )!;
    final fields = tester
        .widgetList<EntryTextField>(find.byType(EntryTextField))
        .toList();
    expect(fields.map((input) => input.label), [
      l10n.auth_email,
      l10n.auth_password,
    ]);
    expect(fields.last.obscureText, isTrue);
  });

  for (final locale in AppLocalizations.supportedLocales) {
    testWidgets(
      'auth modes stay in one row at dialog width for ${locale.languageCode}',
      (tester) async {
        await _pumpModeSwitcher(tester, locale);

        final l10n = AppLocalizations.of(
          tester.element(find.byKey(const Key('auth_mode_switcher'))),
        )!;
        expect(find.byTooltip(l10n.auth_tokenLoginRecommended), findsOneWidget);
        expect(find.text(l10n.auth_credentialsLogin), findsOneWidget);
        expect(find.text(l10n.auth_thirdPartyLogin), findsOneWidget);
        _expectSingleRowInTokenFirstOrder(tester);
        expect(tester.takeException(), isNull);
      },
    );
  }
}

Future<void> _pumpLoginForm(
  WidgetTester tester,
  Locale locale, {
  bool showGuestEntry = true,
}) async {
  await tester.binding.setSurfaceSize(const Size(450, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));

  await tester.pumpWidget(
    ProviderScope(
      overrides: [authNotifierProvider.overrideWith(_FakeAuthNotifier.new)],
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 402,
              child: SingleChildScrollView(
                child: LoginFormContainer(showGuestEntry: showGuestEntry),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _pumpModeSwitcher(WidgetTester tester, Locale locale) async {
  await tester.binding.setSurfaceSize(const Size(450, 300));
  addTearDown(() => tester.binding.setSurfaceSize(null));

  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(
          body: Center(child: SizedBox(width: 370, child: AuthModeSwitcher())),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void _expectSingleRowInTokenFirstOrder(WidgetTester tester) {
  final token = find.byKey(const Key('auth_mode_token'));
  final credentials = find.byKey(const Key('auth_mode_credentials'));
  final thirdParty = find.byKey(const Key('auth_mode_third_party'));

  final tokenTopLeft = tester.getTopLeft(token);
  final credentialsTopLeft = tester.getTopLeft(credentials);
  final thirdPartyTopLeft = tester.getTopLeft(thirdParty);
  expect(tokenTopLeft.dx, lessThan(credentialsTopLeft.dx));
  expect(credentialsTopLeft.dx, lessThan(thirdPartyTopLeft.dx));
  expect(tokenTopLeft.dy, moreOrLessEquals(credentialsTopLeft.dy));
  expect(credentialsTopLeft.dy, moreOrLessEquals(thirdPartyTopLeft.dy));

  final tokenWidth = tester.getSize(token).width;
  expect(tokenWidth, moreOrLessEquals(tester.getSize(credentials).width));
  expect(tokenWidth, moreOrLessEquals(tester.getSize(thirdParty).width));
}
