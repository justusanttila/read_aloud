# read_aloud

A Flutter package that reads English aloud, for any app: with a voice
on the device, or one that a service makes.
README.md says how it works and where things are.

## Checks

- `dart format lib test example/lib example/integration_test` and
  `flutter analyze` (must say "No issues found!") before every commit.
- `flutter test` needs no models, network or sound card.
- `example/integration_test/voices_test.dart` reads with the real models
  (`flutter test integration_test -d linux` in `example/`, under `xvfb-run`
  in a cloud session). It downloads 1.6 GB the first time. Run it after
  changing an engine, the runtime or the model list.
- `example/integration_test/player_test.dart` tries the player and the MP3
  reading without any models; it needs a sound card or a null sink. Run it
  after changing either.
- Builds run only when started by hand; never add push triggers.
- After adding or removing an asset, raise the version in
  `example/pubspec.yaml` in the same commit. Flutter otherwise reuses the old
  list of assets in an existing build, and the example can't open.

## Rules

- No app is named in the code or its settings, and nothing here knows about
  books or chapters.
- No espeak-ng, directly or inside a dependency: it is GPL. Check the licence
  of every dependency and model before adding it.
- Only `lib/src/runtime/onnx_runtime.dart` names the ONNX plugin.
- Model files are pinned to a revision and a SHA-256. Changing one is a
  change of its own.
- The sound symbols have to match Misaki's, which Kokoro was trained with.
- Match the surrounding code. Doc comments are plain prose about what happens
  and why. A behaviour fix comes with a test that fails without it.
