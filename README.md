# Quds Circuit Lab — مختبر قدس للدارات الكهربائية والمحاكاة

**Quds Circuit Lab** is a standalone interactive electrical circuit simulator and SPICE/MNA engineering workbench **built 100% in Quds 1.2**:

- **Quds AOT (Compiled App):** Every single file in [`lib/`](lib/) (`12` pure `.quds` modules, **0** hand-written `.dart` files) is compiled ahead-of-time via `quds build` and Flutter AOT into native Android/Desktop binaries.
- **Embedded Quds Interpreter (Live Circuit Scripting):** Inside the running app, Quds 1.2 also acts as the live interpreted scripting language via `QudsKernel` (`host:circuit` + `host:circuit_ui`), `QudsFlutterKernel`, and `QudsEditorEngine.fromKernel` — enabling live bidirectional synchronization between the visual drag-and-drop schematic board and Quds code!

## Key Capabilities

- **Interactive 60 FPS Drag-and-Drop Schematic Board (`lib/circuit_board_widget.quds`)**: Drag components from the palette, snap terminals on a magnetic grid, draw wires, stretch endpoints, rotate 90°, flip polarity, toggle switches live, and watch glowing electron (`e⁻`) or conventional (`+→`) current flow scale with actual branch amperage.
- **12 Electrical Components (`lib/circuit_model.quds`)**: DC Battery, AC Sine Source, DC Current Source, Resistor, Capacitor, Inductor, Silicon Diode, Glowing LED, SPST Switch, Thermal Lamp, Ground (`0V`), and Wire.
- **SPICE-style MNA Physics Solver (`lib/circuit_solver.quds`)**:
  - Modified Nodal Analysis (MNA) with Gaussian elimination & partial pivoting
  - Iterative nonlinear Diode & LED conduction solver
  - Backward-Euler time-domain transient simulation (`Float64List` waveforms)
  - Parameter sweeps (`R` / `V` vs. current & power)
  - Automatic step-by-step KCL, Node Voltages, Ohm's Law, Equivalent Resistance, and Power equations
- **Zero-Copy Oscilloscope (`lib/circuit_scope_widget.quds`)**: Reads `Float64List` waveform and sweep buffers directly via `QudsKernel.handles`.
- **Live Quds 1.2 Code Editor (`lib/quds_code_editor_pane.quds`)**: Real-time syntax highlighting, diagnostics, context-aware autocomplete for `host:circuit`, one-tap Run (`▶`), bidirectional board-to-code sync, and `quds_kernel.json` schema export.
- **Extensible Quds Plugin View (`QudsKernelHostView`)**: Combines pure-Quds `ui.defineWidget` custom widgets with native Flutter kernel widgets (`circuit:board`, `circuit:scope`, `circuit:equations`).

## Building & Testing

```bash
# 1. Fetch dependencies (pulls `quds` & `quds_codepush_flutter` directly from GitHub)
flutter pub get

# 2. Compile all 12 pure .quds files to .dart_tool/quds/out/lib/
dart run quds:quds build

# 3. Run unit + Flutter workbench tests
flutter test

# 4. Build native Android arm64 release APK from the Quds AOT target
flutter build apk --release --target-platform android-arm64 --target .dart_tool/quds/out/lib/main.dart
```

## Architecture (`100% Pure Quds in lib/`)

| Module | Role |
|---|---|
| `lib/main.quds` | Standalone Flutter entry point (`QudsCircuitLabApp`) |
| `lib/circuit_model.quds` | `GridPoint`, `CircuitComponentType`, `CircuitComponent`, `CircuitDocument` + bidirectional `toQudsSource()` |
| `lib/circuit_solver.quds` | MNA linear solver, nonlinear diode iteration, Backward-Euler transient & parameter sweep engine, step-by-step KCL/Ohm derivation |
| `lib/circuit_kernel.quds` | `QudsCircuitKernelHost` registering `host:circuit`, `host:circuit_ui`, zero-copy `QudsHostHandle`s, undo/redo |
| `lib/circuit_kernel_flutter.quds` | `QudsFlutterKernel` binding native `circuit:board`, `circuit:scope`, `circuit:equations` |
| `lib/circuit_presets.quds` | 6 executable Quds 1.2 circuit presets + pure-Quds `QudsKernelHostView` plugin dashboard |
| `lib/circuit_board_widget.quds` | 60 FPS interactive schematic canvas & glowing electron flow painter |
| `lib/component_inspector_widget.quds` | Real-time component value, frequency, color, polarity & sweep inspector |
| `lib/quds_code_editor_pane.quds` | Embedded Quds 1.2 syntax-highlighted editor with `QudsEditorEngine.fromKernel` autocomplete |
| `lib/circuit_scope_widget.quds` | Multi-channel zero-copy oscilloscope & sweep plotter |
| `lib/calculation_steps_widget.quds` | Pedagogical KCL / Ohm / Power step-by-step cards |
| `lib/quds_circuit_workbench.quds` | Responsive bilingual (Arabic/English) desktop & mobile workbench |
