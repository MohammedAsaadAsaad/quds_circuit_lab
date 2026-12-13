// ignore_for_file: avoid_relative_lib_imports
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds/editor_engine.dart';

import '../.dart_tool/quds/out/lib/circuit_kernel.dart';
import '../.dart_tool/quds/out/lib/circuit_model.dart';
import '../.dart_tool/quds/out/lib/circuit_presets.dart';
import '../.dart_tool/quds/out/lib/main.dart';

void main() {
  group('100% Pure Quds Source Verification', () {
    test('lib/ contains ONLY .quds source files and ZERO hand-written .dart files', () {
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
          reason: 'Expected 100% pure Quds app in lib/, found Dart files: $dartFiles');
    });
  });

  group('Quds Circuit Kernel (Compiled from 100% Quds) — MNA, Nonlinear Diode, Transient & Sweep Solver',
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
  });
}
