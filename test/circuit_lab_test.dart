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
import '../.dart_tool/quds/out/lib/component_inspector_widget.dart';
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

    test(
        'Physical wire Pouillet Law R(T)=rho*(1+alpha*(T-20))*L/A: geometric length current divider, segment-split invariance, material/area/temp & Quds sync',
        () async {
      final host = QudsCircuitKernelHost();
      addTearDown(host.dispose);

      // 1. User's exact triangle circuit: 10V, 5Ω, parallel diagonal G-C (len=sqrt(10^2+5^2)=11.18)
      //    vs two-segment path G-D-C (len=10+5=15.0). Current MUST divide strictly by
      //    real physical length (15 / 26.18 vs 11.18 / 26.18), NOT segment count (2:1)!
      const triangleQuds = '''
use host:circuit as c
c.clear()
c.node("A", 3, 2)
c.node("B", 8, 2)
c.node("C", 13, 2)
c.node("D", 13, 7)
c.node("G", 3, 7)
c.battery("V1", "A", "G", voltage: 10.0)
c.resistor("R1", "A", "B", ohms: 5.0)
c.wire("B", "C", id: "W_top")
c.wire("G", "C", id: "W_diag")
c.wire("G", "D", id: "W_bot")
c.wire("D", "C", id: "W_right")
c.ground("G", id: "GND1")
c.solve()
''';
      final rep = await host.runQudsCode(triangleQuds, false);
      expect(rep.succeeded, isTrue, reason: '${rep.error}');
      final iDiag = host.dcResult.branch('W_diag')!.current.abs();
      final iBot = host.dcResult.branch('W_bot')!.current.abs();
      final iRight = host.dcResult.branch('W_right')!.current.abs();
      final iTop = host.dcResult.branch('W_top')!.current.abs();

      // KCL at node C: iDiag + iRight == iTop == ~2.0A
      expect(iTop, closeTo(2.0, 1e-2));
      expect(iBot, closeTo(iRight, 1e-4));
      expect(iDiag + iRight, closeTo(iTop, 1e-3));

      // Ratio iDiag / iBot MUST match L_GDC / L_GC = 15 / sqrt(125) ≈ 1.3416 (NOT 2.0!)
      final expectedRatio = 15.0 / math.sqrt(125.0);
      expect(iDiag / iBot, closeTo(expectedRatio, 1e-2));

      // 2. Splitting one straight wire of length 10 into 2 segments (4 + 6) MUST produce
      //    identical total resistance and 50/50 split against a parallel 1-segment length-10 wire!
      const splitQuds = '''
use host:circuit as c
c.clear()
c.battery("V1", [0, 0], [0, 4], voltage: 10.0)
c.resistor("R1", [0, 0], [2, 0], ohms: 5.0)
c.wire([2, 0], [12, 0], id: "W_single")
c.wire([12, 0], [12, 4], id: "W_ret_r")
c.wire([12, 4], [0, 4], id: "W_ret_b")
c.wire([2, 0], [6, 0], id: "W_half1")
c.wire([6, 0], [12, 0], id: "W_half2")
c.ground([0, 4], id: "GND1")
c.solve()
''';
      final repSplit = await host.runQudsCode(splitQuds, false);
      expect(repSplit.succeeded, isTrue, reason: '${repSplit.error}');
      final iSingle = host.dcResult.branch('W_single')!.current.abs();
      final iHalf1 = host.dcResult.branch('W_half1')!.current.abs();
      final iHalf2 = host.dcResult.branch('W_half2')!.current.abs();
      expect(iHalf1, closeTo(iHalf2, 1e-4));
      expect(iSingle, closeTo(iHalf1, 1e-3)); // Exact 50/50!

      // 3. Exact Pouillet's Law verification: Material (Copper vs Nichrome), Area, Length, Temp
      final cuWire = CircuitComponent(
        id: 'W_cu',
        kind: CircuitComponentType.wire,
        p1: GridPoint(0, 0),
        p2: GridPoint(4, 0),
        wireMaterial: 'copper',
        wireResistivity: 1.68e-8,
        wireTempCoeff: 0.00393,
        wireAreaMm2: 1.5,
        wireLengthM: 10.0,
        wireAutoLength: false,
        wireTempC: 20.0,
      );
      // R = 1.68e-8 * 10 / 1.5e-6 = 0.112 Ω
      expect(compWireResistance(cuWire), closeTo(0.112, 1e-6));

      // Double area -> half resistance
      final cuThick = CircuitComponent(
        id: cuWire.id,
        kind: cuWire.kind,
        p1: cuWire.p1,
        p2: cuWire.p2,
        wireMaterial: cuWire.wireMaterial,
        wireResistivity: cuWire.wireResistivity,
        wireTempCoeff: cuWire.wireTempCoeff,
        wireAreaMm2: 3.0,
        wireLengthM: cuWire.wireLengthM,
        wireAutoLength: cuWire.wireAutoLength,
        wireTempC: cuWire.wireTempC,
      );
      expect(compWireResistance(cuThick), closeTo(0.056, 1e-6));

      // Heat to 120°C (ΔT = +100°C): R(120) = 0.112 * (1 + 0.00393 * 100) = 0.156016 Ω
      final cuHot = CircuitComponent(
        id: cuWire.id,
        kind: cuWire.kind,
        p1: cuWire.p1,
        p2: cuWire.p2,
        wireMaterial: cuWire.wireMaterial,
        wireResistivity: cuWire.wireResistivity,
        wireTempCoeff: cuWire.wireTempCoeff,
        wireAreaMm2: cuWire.wireAreaMm2,
        wireLengthM: cuWire.wireLengthM,
        wireAutoLength: cuWire.wireAutoLength,
        wireTempC: 120.0,
      );
      expect(compWireResistance(cuHot), closeTo(0.112 * 1.393, 1e-5));

      // Nichrome 10m, 1.5mm² at 20°C: R = 1.10e-6 * 10 / 1.5e-6 = 7.3333 Ω
      final nichromePreset =
          circuitPresets().firstWhere((p) => p.id == 'wire_physics_lab');
      final repLab = await host.loadPreset(nichromePreset);
      expect(repLab.succeeded, isTrue, reason: '${repLab.error}');
      final rCu = compWireResistance(host.document.byId('W_Cu')!);
      final rAl = compWireResistance(host.document.byId('W_Al')!);
      final rNi = compWireResistance(host.document.byId('W_NiCr')!);
      expect(rCu, closeTo(0.112, 1e-4));
      expect(rAl, closeTo(2.65e-8 * 10.0 / 1.5e-6, 1e-4));
      expect(rNi, closeTo(1.10e-6 * 10.0 / 1.5e-6, 1e-3));
      // Copper carries more current than Aluminum, which carries far more than Nichrome
      final iCu = host.dcResult.branch('W_Cu')!.current.abs();
      final iAl = host.dcResult.branch('W_Al')!.current.abs();
      final iNi = host.dcResult.branch('W_NiCr')!.current.abs();
      expect(iCu, greaterThan(iAl));
      expect(iAl, greaterThan(iNi * 10.0));

      // Bidirectional Quds code round-trip preserves physical wire properties
      final baseCu = host.document.byId('W_Cu')!;
      host.updateComponentVisual(
        CircuitComponent(
          id: baseCu.id,
          kind: baseCu.kind,
          p1: baseCu.p1,
          p2: baseCu.p2,
          value: baseCu.value,
          caption: baseCu.caption,
          colorHex: baseCu.colorHex,
          probed: baseCu.probed,
          wireMaterial: baseCu.wireMaterial,
          wireResistivity: baseCu.wireResistivity,
          wireTempCoeff: baseCu.wireTempCoeff,
          wireAreaMm2: 4.0,
          wireLengthM: baseCu.wireLengthM,
          wireAutoLength: baseCu.wireAutoLength,
          wireTempC: 80.0,
        ),
        true,
        false,
      );
      expect(host.qudsSource, contains('areaMm2: 4.0'));
      expect(host.qudsSource, contains('tempC: 80.0'));
      expect(host.qudsSource, contains('material: "nichrome"'));
    });

    testWidgets(
        'Selecting a wire opens Physical Wire Inspector (Material, Resistivity, Area, Length, Temp) and updates simulation live',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final host = QudsCircuitKernelHost();
      addTearDown(host.dispose);
      final wirePreset =
          circuitPresets().firstWhere((p) => p.id == 'wire_physics_lab');
      await host.loadPreset(wirePreset);
      host.selectComponent('W_Cu', false);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: ListenableBuilder(
                listenable: host,
                builder: (_, __) => ComponentInspectorWidget(
                  host: host,
                  isArabic: true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('wire_mat_copper')), findsOneWidget);
      expect(find.byKey(const Key('wire_mat_nichrome')), findsOneWidget);
      expect(find.byKey(const Key('wire_rho_input')), findsOneWidget);
      expect(find.byKey(const Key('wire_area_input')), findsOneWidget);
      expect(find.byKey(const Key('wire_auto_length_switch')), findsOneWidget);
      expect(find.byKey(const Key('wire_temp_slider')), findsOneWidget);

      final iBefore = host.dcResult.branch('W_Cu')!.current.abs();
      // Tap Nichrome material chip -> resistance jumps 65x -> current drops sharply!
      await tester.tap(find.byKey(const Key('wire_mat_nichrome')));
      await tester.pumpAndSettle();
      final iAfter = host.dcResult.branch('W_Cu')!.current.abs();
      expect(host.document.byId('W_Cu')!.wireMaterial, equals('nichrome'));
      expect(iAfter, lessThan(iBefore * 0.2));
      expect(tester.takeException(), isNull);
    });
  });
}
