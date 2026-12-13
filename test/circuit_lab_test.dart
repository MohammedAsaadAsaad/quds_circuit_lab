// ignore_for_file: avoid_relative_lib_imports
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds/editor_engine.dart';

import '../.dart_tool/quds/out/lib/circuit_board_widget.dart';
import '../.dart_tool/quds/out/lib/circuit_kernel.dart';
import '../.dart_tool/quds/out/lib/circuit_model.dart';
import '../.dart_tool/quds/out/lib/circuit_presets.dart';
import '../.dart_tool/quds/out/lib/main.dart';
import '../.dart_tool/quds/out/lib/quds_circuit_workbench.dart';

void main() {
  group('100% Pure Quds Source Verification', () {
    test(
        'lib/ contains ONLY .quds source files and ZERO hand-written .dart files',
        () {
      final libDir = Directory('lib');
      expect(libDir.existsSync(), isTrue);
      final files = libDir
          .listSync(recursive: true)
          .whereType<File>()
          .map((f) => f.path.replaceAll('\\', '/'))
          .toList();
      final qudsFiles = files.where((p) => p.endsWith('.quds')).toList();
      final dartFiles = files.where((p) => p.endsWith('.dart')).toList();
      expect(qudsFiles.length, greaterThanOrEqualTo(12));
      expect(dartFiles, isEmpty,
          reason:
              'Expected 100% pure Quds app in lib/, found Dart files: $dartFiles');
    });
  });

  group(
      'Quds Circuit Kernel (Compiled from 100% Quds) — MNA, Nonlinear Diode, Transient & Sweep Solver',
      () {
    test(
        'solves 5-resistor Wheatstone Bridge to exact analytical values (4.4A, 2.6A, 1.8A, 1A, 1.6A, 2.8A, 2.27Ω, 44W)',
        () async {
      final host = QudsCircuitKernelHost();
      addTearDown(host.dispose);

      final report = await host.loadPreset(circuitPresets().first);
      expect(report.succeeded, isTrue, reason: '${report.error}');

      final dc = host.dcResult;
      expect(dc.converged, isTrue);
      expect(dc.nodeVoltages['L']!, closeTo(5.2, 1e-2));
      expect(dc.nodeVoltages['R']!, closeTo(7.2, 1e-2));
      expect(dc.branch('R1')!.current.abs(), closeTo(2.6, 1e-2));
      expect(dc.branch('R2')!.current.abs(), closeTo(1.8, 1e-2));
      expect(dc.branch('R_mid')!.current.abs(), closeTo(1.0, 1e-2));
      expect(dc.branch('R3')!.current.abs(), closeTo(1.6, 1e-2));
      expect(dc.branch('R4')!.current.abs(), closeTo(2.8, 1e-2));
      expect(dc.totalCurrent, closeTo(4.4, 1e-2));
      expect(dc.equivalentResistance, closeTo(10.0 / 4.4, 1e-2));
      expect(dc.totalPower, closeTo(44.0, 0.1));
      expect(dc.steps.length, greaterThanOrEqualTo(3));
    });

    test(
        'all 6 Quds presets execute cleanly with zero errors & valid waveforms',
        () async {
      final host = QudsCircuitKernelHost();
      addTearDown(host.dispose);

      final engine = host.createEditorEngine();

      for (final preset in circuitPresets()) {
        final analysis =
            engine.analyze(preset.source, file: '${preset.id}.quds');
        final errs = analysis.diagnostics
            .where((d) => d.severity == QudsDiagnosticSeverity.error)
            .toList();
        expect(errs, isEmpty,
            reason: 'Preset ${preset.id} static errors: $errs');

        final report = await host.loadPreset(preset);
        expect(
          report.succeeded,
          isTrue,
          reason: 'Preset ${preset.id} runtime error: ${report.error}',
        );
        expect(host.dcResult.converged, isTrue);
      }
    });

    test('RC transient curve matches theoretical V(tau) ≈ 12 * (1 - e^-1)',
        () async {
      final host = QudsCircuitKernelHost();
      addTearDown(host.dispose);

      final rcPreset =
          circuitPresets().firstWhere((p) => p.id == 'rc_charging');
      final report = await host.loadPreset(rcPreset);
      expect(report.succeeded, isTrue, reason: '${report.error}');

      final tr = host.transientResult!;
      final idxAtTau = (0.05 / tr.dt).round();
      final vcAtTau = tr.branchVoltages['C1']![idxAtTau].abs();
      final theoretical = 12.0 * (1.0 - math.exp(-1.0)); // ~7.585V
      expect(vcAtTau, closeTo(theoretical, 0.45));
      expect(tr.branchVoltages['C1']!.last.abs(), closeTo(12.0, 0.25));
    });

    test('switch toggle turns LED & Lamp ON and OFF cleanly', () async {
      final host = QudsCircuitKernelHost();
      addTearDown(host.dispose);

      final ledPreset =
          circuitPresets().firstWhere((p) => p.id == 'led_switch');
      await host.loadPreset(ledPreset);
      expect(host.dcResult.branch('LED1')!.conducting, isTrue);
      expect(host.dcResult.branch('LED1')!.current.abs(), greaterThan(0.05));

      host.toggleSwitchVisual('SW1');
      expect(host.dcResult.branch('LED1')!.current.abs(), lessThan(1e-4));
      expect(host.dcResult.branch('LP1')!.current.abs(), lessThan(1e-4));
      expect(host.qudsSource, contains('closed: false'));

      host.undo();
      expect(host.dcResult.branch('LED1')!.current.abs(), greaterThan(0.05));
    });

    test(
        'bidirectional Visual <-> Quds Code sync & QudsEditorEngine completions',
        () async {
      final host = QudsCircuitKernelHost();
      addTearDown(host.dispose);

      host.addComponentVisual(
        CircuitComponentType.dcSource,
        GridPoint(2, 2),
        GridPoint(2, 6),
        12.0,
        null,
        true,
      );
      host.addComponentVisual(
        CircuitComponentType.resistor,
        GridPoint(2, 2),
        GridPoint(6, 2),
        6.0,
        null,
        true,
      );
      host.addComponentVisual(
        CircuitComponentType.wire,
        GridPoint(6, 2),
        GridPoint(6, 6),
        null,
        null,
        true,
      );
      host.addComponentVisual(
        CircuitComponentType.wire,
        GridPoint(6, 6),
        GridPoint(2, 6),
        null,
        null,
        true,
      );

      expect(host.dcResult.totalCurrent, closeTo(2.0, 1e-2));
      expect(host.qudsSource, contains('c.battery("V1"'));
      expect(host.qudsSource, contains('c.resistor("R1"'));

      final edited =
          host.qudsSource.replaceFirst('voltage: 12.0', 'voltage: 24.0');
      final runRes = await host.runQudsCode(edited, true);
      expect(runRes.succeeded, isTrue, reason: '${runRes.error}');
      expect(host.dcResult.totalCurrent, closeTo(4.0, 1e-2));

      final engine = host.createEditorEngine();
      const snippet = 'use host:circuit as c\nc.';
      final completions = engine.completeAt(snippet, snippet.length);
      expect(
        completions.map((c) => c.label),
        containsAll(['resistor', 'battery', 'acSource', 'solve', 'sweep']),
      );
      final schema =
          QudsKernelSchema.tryFromJsonString(host.exportSchemaJson());
      expect(schema, isNotNull);
      expect(schema!.kernelId, 'quds_circuit_lab');
      expect(schema.widgets.map((w) => w.name),
          containsAll(['circuit:board', 'circuit:scope', 'circuit:equations']));
    });
  });

  group('QudsCircuitLabApp (100% Quds AOT) Flutter Workbench Widget Tests', () {
    testWidgets(
        'wide desktop layout renders live Wheatstone Bridge, Quds Code Editor, Scope, and QudsKernelHostView plugin tab',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(QudsCircuitLabApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.text('مختبر قدس للدارات'), findsOneWidget);
      expect(find.textContaining('4.40A'), findsOneWidget);
      expect(find.textContaining('44.0W'), findsOneWidget);

      await tester.tap(find.text('كود قدس'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('تشغيل'), findsOneWidget);

      await tester.tap(find.text('الراسم'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('V(t)'), findsOneWidget);

      await tester.tap(find.text('إضافة'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 150));
      expect(
        find.textContaining('Quds Plugin View (quds_circuit_lab'),
        findsOneWidget,
      );
      expect(find.text('V × 1.25'), findsOneWidget);

      await tester.tap(find.text('V × 1.25'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.textContaining('5.50A'), findsOneWidget);
    });

    testWidgets(
        'mobile portrait layout navigates cleanly across Board, Quds Code, Scope, and Quds UI tabs with zero overflow',
        (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(QudsCircuitLabApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.text('مختبر قدس للدارات'), findsOneWidget);
      expect(find.text('الدارة'), findsOneWidget);
      expect(find.text('كود قدس'), findsOneWidget);
      expect(find.text('الراسم'), findsOneWidget);
      expect(find.text('إضافة قدس'), findsOneWidget);

      await tester.tap(find.text('كود قدس'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('تشغيل'), findsOneWidget);

      await tester.tap(find.text('الراسم'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('V(t)'), findsOneWidget);

      await tester.tap(find.text('إضافة قدس'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('V × 1.25'), findsOneWidget);
    });

    testWidgets(
        'mobile horizontal palette scrolls to browse all components without accidental drops, while vertical drag drops onto board',
        (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final host = QudsCircuitKernelHost();
      addTearDown(host.dispose);
      await host.loadPreset(circuitPresets().first);
      final initialCount = host.document.components.length;

      await tester.pumpWidget(
        MaterialApp(
          home: QudsCircuitWorkbench(initialHost: host),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      // Verify early palette items are visible and far items are off-screen.
      expect(find.text('بطارية DC'), findsOneWidget);
      expect(find.text('مسح الكل'), findsNothing);

      final paletteFinder = find.byType(ListView).first;
      final paletteRect = tester.getRect(paletteFinder);
      final paletteScroll = Scrollable.of(
        tester.element(find.text('بطارية DC')),
      ).position;
      expect(paletteScroll.pixels, equals(0.0));

      // Start dragging horizontally directly ON the 'بطارية DC' Draggable chip!
      // In RTL, dragging rightward (+dx) scrolls toward the far end of the palette.
      final firstChipStart = tester.getCenter(find.text('بطارية DC'));
      await tester.dragFrom(firstChipStart, const Offset(160, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));

      expect(
        paletteScroll.pixels,
        greaterThan(80.0),
        reason:
            'Horizontal drag directly on a Draggable chip must scroll the palette.',
      );
      expect(
        host.document.components.length,
        initialCount,
        reason:
            'Horizontal scrolling over palette chips must not spawn components.',
      );

      // Keep swiping horizontally across the palette strip until reaching the end.
      for (var i = 0; i < 8 && find.text('مسح الكل').evaluate().isEmpty; i++) {
        await tester.dragFrom(
          Offset(paletteRect.left + 60, paletteRect.center.dy),
          const Offset(260, 0),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
      }

      // Far end components must now be reachable & ZERO accidental drops occurred!
      expect(find.text('أرضي 0V'), findsOneWidget);
      expect(find.text('مسح الكل'), findsOneWidget);
      expect(
        host.document.components.length,
        initialCount,
        reason:
            'Browsing all the way to the end of the palette must not spawn components.',
      );

      // Scroll back to start so 'مقاومة' is visible, then drag vertically down onto the board.
      for (var i = 0; i < 8 && find.text('مقاومة').evaluate().isEmpty; i++) {
        await tester.dragFrom(
          Offset(paletteRect.right - 60, paletteRect.center.dy),
          const Offset(-260, 0),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
      }

      expect(find.text('مقاومة'), findsOneWidget);
      final resistorChipCenter = tester.getCenter(find.text('مقاومة'));
      final boardCenter =
          tester.getCenter(find.byType(InteractiveCircuitBoard));
      await tester.dragFrom(
        resistorChipCenter,
        boardCenter - resistorChipCenter,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(
        host.document.components.length,
        initialCount + 1,
        reason:
            'Vertical drag from mobile palette onto the board must drop a new component.',
      );
    });
  });

  group('Regression Suite — Open-Circuit Physics & Zero-Lag Dragging', () {
    test(
        'open circuit with 1A current source and dangling wire has strictly 0 A current (no ghost leakage), and carries 1 A once closed',
        () {
      final host = QudsCircuitKernelHost();
      addTearDown(host.dispose);

      // Exact topology from user report: 1A current source, lamp 12Ω, resistor 10Ω,
      // and wire W3 left open (not connected to resistor's open terminal).
      host.addComponentVisual(
        CircuitComponentType.currentSource,
        GridPoint(2, 6),
        GridPoint(6, 9),
        1.0,
        null,
        false,
      ); // I1
      host.addComponentVisual(
        CircuitComponentType.wire,
        GridPoint(2, 6),
        GridPoint(4, 3),
        null,
        null,
        false,
      ); // W1
      host.addComponentVisual(
        CircuitComponentType.lamp,
        GridPoint(4, 3),
        GridPoint(8, 3),
        12.0,
        null,
        false,
      ); // LP1
      host.addComponentVisual(
        CircuitComponentType.wire,
        GridPoint(8, 3),
        GridPoint(12, 6),
        null,
        null,
        false,
      ); // W2
      host.addComponentVisual(
        CircuitComponentType.resistor,
        GridPoint(12, 6),
        GridPoint(9, 6),
        10.0,
        null,
        false,
      ); // R1 (left end at (9,6) is OPEN!)
      host.addComponentVisual(
        CircuitComponentType.wire,
        GridPoint(6, 9),
        GridPoint(7, 8),
        null,
        null,
        false,
      ); // W3 (dangling open tip at (7,8)!)

      final openDc = host.dcResult;
      expect(openDc.converged, isTrue);
      expect(openDc.totalCurrent, equals(0.0));
      expect(openDc.totalPower, equals(0.0));
      expect(openDc.branch('I1')!.current, equals(0.0));
      expect(openDc.branch('I1')!.conducting, isFalse);
      expect(openDc.branch('W3')!.current, equals(0.0));
      expect(openDc.branch('LP1')!.current, equals(0.0));
      expect(openDc.branch('R1')!.current, equals(0.0));
      expect(openDc.warnings, isNotEmpty);

      // Now close the loop by connecting W3's open end to R1's open end (9, 6).
      host.moveTerminalVisual('W3', false, GridPoint(9, 6), false, false);
      final closedDc = host.dcResult;
      expect(closedDc.converged, isTrue);
      expect(closedDc.warnings, isEmpty);
      expect(closedDc.totalCurrent, closeTo(1.0, 1e-3));
      expect(closedDc.branch('I1')!.current.abs(), closeTo(1.0, 1e-3));
      expect(closedDc.branch('W3')!.current.abs(), closeTo(1.0, 1e-3));
      expect(closedDc.branch('LP1')!.current.abs(), closeTo(1.0, 1e-3));
      expect(closedDc.branch('R1')!.current.abs(), closeTo(1.0, 1e-3));
      expect(closedDc.totalPower, closeTo(22.0, 0.1));
    });

    test(
        'closed DC loop with dangling wire has 0 A on the dangling wire, and multiple Ground symbols form a valid return path',
        () {
      final host = QudsCircuitKernelHost();
      addTearDown(host.dispose);

      // Battery + Resistor closed through TWO separate ground symbols + dangling wire on +12V.
      host.addComponentVisual(
        CircuitComponentType.dcSource,
        GridPoint(2, 2),
        GridPoint(2, 6),
        12.0,
        null,
        false,
      ); // V1
      host.addComponentVisual(
        CircuitComponentType.ground,
        GridPoint(2, 6),
        GridPoint(2, 6),
        null,
        null,
        false,
      ); // GND1
      host.addComponentVisual(
        CircuitComponentType.resistor,
        GridPoint(2, 2),
        GridPoint(6, 6),
        6.0,
        null,
        false,
      ); // R1
      host.addComponentVisual(
        CircuitComponentType.ground,
        GridPoint(6, 6),
        GridPoint(6, 6),
        null,
        null,
        false,
      ); // GND2
      host.addComponentVisual(
        CircuitComponentType.wire,
        GridPoint(2, 2),
        GridPoint(2, 0),
        null,
        null,
        false,
      ); // W1 dangling!

      final dc = host.dcResult;
      expect(dc.converged, isTrue);
      expect(dc.branch('R1')!.current.abs(), closeTo(2.0, 1e-2));
      expect(dc.branch('W1')!.current, equals(0.0));
      expect(dc.branch('W1')!.v1, closeTo(12.0, 1e-2));
      expect(dc.branch('W1')!.v2, closeTo(12.0, 1e-2));
      expect(dc.branch('W1')!.voltageDrop, closeTo(0.0, 1e-4));
    });

    test(
        'deferred drag moves run fast DC-only updates with 0 full-host rebuilds until commitDeferredEdit()',
        () async {
      final host = QudsCircuitKernelHost();
      addTearDown(host.dispose);
      await host.loadPreset(circuitPresets().first);

      var fullNotifies = 0;
      var boardNotifies = 0;
      host.addListener(() => fullNotifies++);
      host.boardNotifier.addListener(() => boardNotifies++);

      final sw = Stopwatch()..start();
      for (var i = 0; i < 20; i++) {
        host.moveComponentVisual('R1', 1, 0, i == 0, true);
      }
      sw.stop();

      expect(
        fullNotifies,
        equals(0),
        reason:
            'Dragging with deferHeavy must not trigger full-workbench rebuilds.',
      );
      expect(boardNotifies, equals(20));
      expect(
        sw.elapsedMilliseconds,
        lessThan(200),
        reason: '20 DC-only drag moves should finish in a few milliseconds.',
      );

      host.commitDeferredEdit();
      expect(fullNotifies, equals(1));
      expect(host.qudsSource, contains('c.resistor("R1"'));
    });
  });
}
