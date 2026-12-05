import "dart:convert";
import "dart:io";

import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";
import "package:http/http.dart" as http;
import "package:http/testing.dart";
import "package:hydracam/master/master_announcer.dart";
import "package:hydracam/master/master_server.dart";
import "package:hydracam/master/master_screen.dart";
import "package:hydracam/screens/camera_setup_preview_screen.dart";
import "package:hydracam/screens/master_video_recording_screen.dart";
import "package:hydracam/services/auth0_m2m_service.dart";
import "package:hydracam/services/battery_service.dart";
import "package:hydracam/services/camera_service_singleton.dart";
import "package:hydracam/services/debug_session_registry.dart";
import "package:hydracam/services/hydracam_api_service.dart";
import "package:hydracam/services/network_info_service.dart";
import "package:hydracam/services/session_manager.dart";
import "package:hydracam/services/settings_service.dart";
import "package:hydracam/services/storage_service.dart";
import "package:mocktail/mocktail.dart";
// ignore: depend_on_referenced_packages
import "package:path_provider_platform_interface/path_provider_platform_interface.dart";
import "package:shared_preferences/shared_preferences.dart";

import "../test_utils/mock_services.dart";

class MockMasterAnnouncer extends Mock implements MasterAnnouncer {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final pathProvider = _MasterScreenPathProvider();

  setUpAll(() {
    PathProviderPlatform.instance = pathProvider;
    StorageService.configureMonitoring(enabled: false);
    BatteryService.configureMonitoring(enabled: false);
    if (!CameraServiceSingleton.isInitialized) {
      CameraServiceSingleton.initialize(
        StorageService(
          messengerState: null,
          lowStorageThreshold: 1.5,
          criticalStorageThreshold: 0.5,
          onCriticalStorageCallback: () async {},
        ),
        useMockCamera: true,
      );
    }
  });

  setUp(() async {
    M2MAuthService.overrideTokenForTests("test-token");
    SharedPreferences.setMockInitialValues({
      "masterShouldRecord": true,
      "timerDuration": 0,
      "autoUploadMaterials": false,
      "deleteLocalAfterUpload": false,
    });
    SettingsService.overrideMasterShouldRecord(true);
    SettingsService.overrideTimerDuration(0);
    if (SessionManager.instance.isSessionActive) {
      await SessionManager.instance.endSession();
    }
    pathProvider.resetDocumentsDir();
  });

  tearDown(() async {
    HydraCamApiService.resetHttpClient();
    SettingsService.clearTestOverrides();
    await _disposeMasterScreenSession();
    pathProvider.resetDocumentsDir();
  });

  tearDownAll(() {
    StorageService.configureMonitoring(enabled: true);
    BatteryService.configureMonitoring(enabled: true);
    pathProvider.dispose();
  });

  testWidgets("start area uses service-session language", (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MasterScreen(),
      ),
    );
    await tester.pump();

    expect(
        find.widgetWithText(ElevatedButton, "Start Session"), findsOneWidget);
    expect(
      find.widgetWithText(ElevatedButton, "Load Existing Session"),
      findsOneWidget,
    );
    expect(
      find.widgetWithText(ElevatedButton, "Review Stored Media"),
      findsOneWidget,
    );
    expect(find.textContaining("Or..."), findsNothing);
    expect(find.textContaining("Local Sessions"), findsNothing);
  });

  testWidgets("setup shows generated session naming controls", (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MasterScreen(),
      ),
    );
    await tester.pump();

    expect(find.text("Session name"), findsOneWidget);
    expect(find.text("Squash match"), findsOneWidget);
    expect(find.byKey(const ValueKey("sessionNameField")), findsOneWidget);
    expect(
      find.byKey(const ValueKey("resetGeneratedSessionNameButton")),
      findsOneWidget,
    );
  });

  testWidgets("start session button creates backend session", (tester) async {
    Uri? requestedUri;
    Map<String, dynamic>? requestBody;
    HydraCamApiService.configureHttpClient(
      MockClient((request) async {
        requestedUri = request.url;
        requestBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          '{"guid":"master-screen-guid","sessionId":"master-session-id"}',
          200,
        );
      }),
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: MasterScreen(),
      ),
    );
    await tester.pump();

    expect(find.text("No active session"), findsWidgets);
    expect(find.text("Connected clients: 0"), findsOneWidget);
    expect(find.byIcon(Icons.devices_outlined), findsOneWidget);
    expect(find.byIcon(Icons.event_busy_outlined), findsOneWidget);
    expect(
      find.widgetWithText(ElevatedButton, "Start Session"),
      findsOneWidget,
    );

    await _selectAirportCourt1(tester);

    await tester.tap(find.widgetWithText(ElevatedButton, "Start Session"));
    await tester.pumpAndSettle();

    expect(find.textContaining("Squash match - Airport Squash"), findsWidgets);
    expect(find.textContaining("Session Active:"), findsNothing);
    expect(find.text("Session active"), findsOneWidget);
    expect(find.byIcon(Icons.event_available_outlined), findsOneWidget);
    expect(find.text("Connected clients: 0"), findsOneWidget);
    expect(find.widgetWithText(ElevatedButton, "Take Photo"), findsOneWidget);
    expect(
      find.widgetWithText(ElevatedButton, "Start Recording"),
      findsOneWidget,
    );
    expect(find.widgetWithText(ElevatedButton, "End Session"), findsOneWidget);
    expect(
      find.widgetWithText(ElevatedButton, "Add Media from Gallery"),
      findsOneWidget,
    );

    expect(SessionManager.instance.sessionGuid, "master-screen-guid");
    expect(SessionManager.instance.isCurrentSessionDebug, isTrue);
    expect(
      SessionManager.instance.currentSession?.sessionId,
      "master-session-id",
    );
    expect(
      SessionManager.instance.currentSession?.displayName,
      startsWith("Squash match - Airport Squash"),
    );
    expect(requestedUri?.path, "/_hydracam_service/api/sessions/create");
    expect(requestedUri?.queryParameters["courtGuid"],
        "16de47b8-535a-4950-b275-b8b6982c7b8d");
    expect(requestBody?["SessionId"], startsWith("debug-"));
    expect(
      await DebugSessionRegistry().list(),
      [
        const DebugSessionRef(
          sessionGuid: "master-screen-guid",
          sessionId: "master-session-id",
        ),
      ],
    );

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets("starting without a court requires explicit confirmation",
      (tester) async {
    var createSessionCalls = 0;
    HydraCamApiService.configureHttpClient(
      MockClient((request) async {
        createSessionCalls += 1;
        return http.Response(
          '{"guid":"no-court-guid","sessionId":"no-court-id"}',
          200,
        );
      }),
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: MasterScreen(),
      ),
    );
    await tester.pump();

    await tester.tap(find.widgetWithText(ElevatedButton, "Start Session"));
    await tester.pumpAndSettle();

    expect(find.text("Start without court?"), findsOneWidget);
    expect(createSessionCalls, 0);

    await tester.tap(find.widgetWithText(FilledButton, "Start Without Court"));
    await tester.pumpAndSettle();

    expect(createSessionCalls, 1);
    expect(SessionManager.instance.sessionGuid, "no-court-guid");
    expect(
      SessionManager.instance.currentSession?.displayName,
      startsWith("Squash match - "),
    );

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets("disposing master screen does not end active session",
      (tester) async {
    final masterServer = MockMasterServer();
    final announcer = MockMasterAnnouncer();
    when(() => masterServer.cameraService)
        .thenReturn(CameraServiceSingleton.instance);
    when(() => masterServer.getConnectedDeviceInfos()).thenReturn([]);
    when(() => masterServer.getConnectedDeviceIds()).thenReturn([]);
    when(() => masterServer.startServer()).thenAnswer((_) async {});
    when(() => masterServer.stopServer()).thenReturn(null);
    when(() => announcer.startBroadcasting()).thenReturn(null);
    when(() => announcer.stopBroadcasting()).thenReturn(null);
    await tester.pumpWidget(
      MaterialApp(
        home: MasterScreen(
          masterServer: masterServer,
          announcer: announcer,
        ),
      ),
    );
    await tester.pump();

    SessionManager.instance.startSession(
      "dispose-contract-guid",
      "dispose-contract-session-id",
      deviceType: "Master",
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();

    expect(SessionManager.instance.isSessionActive, isTrue);
    expect(SessionManager.instance.sessionGuid, "dispose-contract-guid");

    await tester.runAsync(SessionManager.instance.endSession);

    expect(SessionManager.instance.isSessionActive, isFalse);
    verify(() => masterServer.startServer()).called(1);
    verify(() => masterServer.stopServer()).called(1);
    verify(() => announcer.startBroadcasting()).called(1);
    verify(() => announcer.stopBroadcasting()).called(1);
  });

  testWidgets("known devices modal shows slave session media diagnostics",
      (tester) async {
    final masterServer = MockMasterServer();
    final announcer = MockMasterAnnouncer();
    when(() => masterServer.cameraService)
        .thenReturn(CameraServiceSingleton.instance);
    when(() => masterServer.getConnectedDeviceInfos()).thenReturn([
      ConnectedDeviceInfo(
        deviceId: "slave-session-media-device",
        remoteIp: "192.168.178.62",
        networkStatus: ConnectedDeviceNetworkStatus.ready,
        registeredAt: DateTime.utc(2026, 6, 17, 16),
        lastSeen: DateTime.utc(2026, 6, 17, 16, 0, 1),
        reportedSessionGuid: "slave-session-guid",
        sessionMedia: const {
          "photoCount": 2,
          "videoCount": 1,
          "pendingUploadCount": 1,
          "uploadedCount": 2,
        },
      ),
    ]);
    when(() => masterServer.getConnectedDeviceIds())
        .thenReturn(["slave-session-media-device"]);
    when(() => masterServer.startServer()).thenAnswer((_) async {});
    when(() => masterServer.stopServer()).thenReturn(null);
    when(() => announcer.startBroadcasting()).thenReturn(null);
    when(() => announcer.stopBroadcasting()).thenReturn(null);

    await tester.pumpWidget(
      MaterialApp(
        home: MasterScreen(
          masterServer: masterServer,
          announcer: announcer,
        ),
      ),
    );
    await tester.pump();

    final connectedClientsControl = find
        .ancestor(
          of: find.text("Connected clients: 0"),
          matching: find.byType(GestureDetector),
        )
        .last;
    await tester.tap(connectedClientsControl);
    await tester.pumpAndSettle();

    expect(find.text("Known Devices"), findsOneWidget);
    expect(
      find.textContaining("Reported session: slave-session-guid"),
      findsOneWidget,
    );
    expect(
      find.textContaining("Media: 2 photos, 1 video, 1 pending, 2 uploaded"),
      findsOneWidget,
    );
    expect(find.textContaining("Registered:"), findsOneWidget);
    expect(find.textContaining("Last seen:"), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets("start uploads control tells slaves to upload queued media",
      (tester) async {
    final masterServer = MockMasterServer();
    final announcer = MockMasterAnnouncer();
    when(() => masterServer.cameraService)
        .thenReturn(CameraServiceSingleton.instance);
    when(() => masterServer.startServer()).thenAnswer((_) async {});
    when(() => masterServer.stopServer()).thenReturn(null);
    when(() => masterServer.sendCommand("startUploadingAll")).thenReturn(null);
    when(() => announcer.startBroadcasting()).thenReturn(null);
    when(() => announcer.stopBroadcasting()).thenReturn(null);
    SessionManager.instance.joinSession(
      "master-upload-control-guid",
      "master-upload-control-id",
      deviceType: "Master",
    );

    await tester.pumpWidget(
      MaterialApp(
        home: MasterScreen(
          masterServer: masterServer,
          announcer: announcer,
        ),
      ),
    );
    await tester.pump();

    final uploadControl = find.widgetWithText(ElevatedButton, "Start Uploads");
    expect(uploadControl, findsOneWidget);

    await tester.tap(uploadControl);
    await tester.pump();

    verify(() => masterServer.sendCommand("startUploadingAll")).called(1);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets("active session command panel fits compact orientations",
      (tester) async {
    addTearDown(() async {
      await tester.binding.setSurfaceSize(null);
    });

    final masterServer = MockMasterServer();
    final announcer = MockMasterAnnouncer();
    when(() => masterServer.cameraService)
        .thenReturn(CameraServiceSingleton.instance);
    when(() => masterServer.getConnectedDeviceInfos()).thenReturn([]);
    when(() => masterServer.getConnectedDeviceIds()).thenReturn([]);
    when(() => masterServer.startServer()).thenAnswer((_) async {});
    when(() => masterServer.stopServer()).thenReturn(null);
    when(() => announcer.startBroadcasting()).thenReturn(null);
    when(() => announcer.stopBroadcasting()).thenReturn(null);
    SessionManager.instance.joinSession(
      "compact-layout-session-guid",
      "compact-layout-session-id",
      deviceType: "Master",
    );

    for (final size in const [
      Size(360, 640),
      Size(640, 360),
    ]) {
      await tester.binding.setSurfaceSize(size);
      await tester.pumpWidget(
        MaterialApp(
          home: MasterScreen(
            masterServer: masterServer,
            announcer: announcer,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text("Session: compact-layout-session-guid"), findsOneWidget);
      expect(find.textContaining("Session Active:"), findsNothing);
      expect(find.widgetWithText(ElevatedButton, "Take Photo"), findsOneWidget);
      expect(
        find.widgetWithText(ElevatedButton, "Start Recording"),
        findsOneWidget,
      );
      _expectEqualButtonGeometry(tester, const [
        "Take Photo",
        "Start Recording",
        "End Session",
        "Start Uploads",
        "Add Media from Gallery",
      ]);
      expect(tester.takeException(), isNull);
    }

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets("phone portrait session panel lays out with slaves connected",
      (tester) async {
    // Regression 2026-12-05: on a Galaxy S9 (360x740 dp) the portrait
    // session panel threw "LayoutBuilder does not support returning
    // intrinsic dimensions" from IntrinsicHeight and rendered blank.
    // setSurfaceSize leaves MediaQuery landscape (800x600), so drive the
    // view itself to get the portrait branch a real phone takes.
    tester.view.physicalSize = const Size(1080, 2220);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    final masterServer = MockMasterServer();
    final announcer = MockMasterAnnouncer();
    final slaves = [
      for (var i = 0; i < 3; i++)
        ConnectedDeviceInfo(
          deviceId: "phone-slave-$i",
          remoteIp: "192.168.178.${130 + i}",
          networkStatus: ConnectedDeviceNetworkStatus.ready,
          registeredAt: DateTime.utc(2026, 12, 5, 9),
          lastSeen: DateTime.utc(2026, 12, 5, 9, 0, 1),
        ),
    ];
    when(() => masterServer.cameraService)
        .thenReturn(CameraServiceSingleton.instance);
    when(() => masterServer.getConnectedDeviceInfos()).thenReturn(slaves);
    when(() => masterServer.getConnectedDeviceIds())
        .thenReturn([for (final s in slaves) s.deviceId]);
    when(() => masterServer.startServer()).thenAnswer((_) async {});
    when(() => masterServer.stopServer()).thenReturn(null);
    when(() => announcer.startBroadcasting()).thenReturn(null);
    when(() => announcer.stopBroadcasting()).thenReturn(null);
    SessionManager.instance.joinSession(
      "phone-portrait-session-guid",
      "phone-portrait-session-id",
      deviceType: "Master",
    );

    await tester.pumpWidget(
      MaterialApp(
        home: MasterScreen(
          masterServer: masterServer,
          announcer: announcer,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(tester.takeException(), isNull);
    final record = find.widgetWithText(ElevatedButton, "Start Recording");
    expect(record, findsOneWidget);
    expect(tester.getSize(record).height, greaterThan(0));

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets("recording start path opens master video preview",
      (tester) async {
    addTearDown(() async {
      await tester.binding.setSurfaceSize(null);
    });
    await tester.binding.setSurfaceSize(const Size(900, 1200));
    HydraCamApiService.configureHttpClient(
      MockClient((request) async {
        return http.Response(
          '{"guid":"recording-preview-guid","sessionId":"recording-preview-id"}',
          200,
        );
      }),
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: MasterScreen(),
      ),
    );
    await tester.pump();

    await tester.tap(find.widgetWithText(ElevatedButton, "Start Session"));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, "Start Without Court"));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(ElevatedButton, "Start Recording"));
    await tester.pumpAndSettle();

    expect(find.text("Prepare Camera"), findsOneWidget);

    final previewStartButton = find.descendant(
      of: find.byType(CameraSetupPreviewContent),
      matching: find.widgetWithText(ElevatedButton, "Start Recording"),
    );
    final button = tester.widget<ElevatedButton>(previewStartButton);
    button.onPressed?.call();
    for (var i = 0;
        i < 20 && find.byType(MasterVideoRecordingScreen).evaluate().isEmpty;
        i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.byType(MasterVideoRecordingScreen), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}

Future<void> _disposeMasterScreenSession() async {
  if (SessionManager.instance.isSessionActive) {
    await SessionManager.instance.endSession();
  }
}

Future<void> _selectAirportCourt1(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey("sportsCenterDropdown")));
  await tester.pumpAndSettle();
  await tester.tap(find.text("Airport Squash & Fitness Berlin").last);
  await tester.pumpAndSettle();

  final court = find.byKey(
    const ValueKey("court-16de47b8-535a-4950-b275-b8b6982c7b8d"),
  );
  await tester.ensureVisible(court);
  await tester.tap(court);
  await tester.pumpAndSettle();
}

void _expectEqualButtonGeometry(WidgetTester tester, List<String> labels) {
  final sizes = labels
      .map(
          (label) => tester.getSize(find.widgetWithText(ElevatedButton, label)))
      .toList();
  final first = sizes.first;
  for (final size in sizes.skip(1)) {
    expect(size.width, closeTo(first.width, 0.1));
    expect(size.height, closeTo(first.height, 0.1));
  }
  expect(first.height, closeTo(48, 0.1));
}

class _MasterScreenPathProvider extends PathProviderPlatform {
  Directory? _documentsDir;

  Directory get documentsDir {
    _documentsDir ??= Directory.systemTemp.createTempSync("master_screen_docs");
    return _documentsDir!;
  }

  @override
  Future<String?> getApplicationDocumentsPath() async {
    return documentsDir.path;
  }

  void resetDocumentsDir() {
    if (_documentsDir != null && _documentsDir!.existsSync()) {
      _documentsDir!.deleteSync(recursive: true);
    }
    _documentsDir = null;
  }

  void dispose() {
    resetDocumentsDir();
  }
}
