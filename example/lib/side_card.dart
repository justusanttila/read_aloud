import 'package:material_ui/material_ui.dart';
import 'package:read_aloud/read_aloud.dart';

import 'comparison.dart';

/// Model, voice, speed and result of one side.
class SideCard extends StatelessWidget {
  const SideCard({
    super.key,
    required this.comparison,
    required this.side,
    required this.onPlay,
  });

  final Comparison comparison;
  final Side side;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final model = side.model;
    final reading = comparison.reading == side;
    final error = comparison.errors[model.id];
    return Card.outlined(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: reading
              ? theme.colorScheme.primary
              : theme.colorScheme.outlineVariant,
          width: reading ? 2 : 1,
        ),
      ),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Row(
              spacing: 12,
              children: [
                Text(side.label, style: theme.textTheme.headlineSmall),
                Expanded(
                  child: _Picker<SpeechModel>(
                    label: 'Model',
                    value: model,
                    values: {
                      for (final model in SpeechModel.all) model: model.name,
                    },
                    onChanged: comparison.busy
                        ? null
                        : (model) => comparison.change(side, model: model),
                  ),
                ),
                Expanded(
                  child: _Picker<String>(
                    label: 'Voice',
                    value: side.voice,
                    values: {
                      for (final voice in model.voices) voice.id: voice.name,
                    },
                    details: {
                      for (final voice in model.voices)
                        voice.id: ?voice.description,
                    },
                    onChanged: comparison.busy
                        ? null
                        : (voice) => comparison.change(side, voice: voice),
                  ),
                ),
              ],
            ),
            if (side.chosen.description case final description?)
              Text(description, style: theme.textTheme.bodySmall),
            if (model.hasSpeed)
              SliderSetting(
                label: 'Speed',
                value: side.speed.clamp(model.slowest, model.fastest),
                min: model.slowest,
                max: model.fastest,
                divisions: ((model.fastest - model.slowest) * 20).round(),
                shown: asTimes(side.speed, 2),
                onChanged: comparison.busy
                    ? null
                    : (speed) => comparison.change(side, speed: speed),
              ),
            if (side.steps case final steps?)
              SliderSetting(
                label: 'Steps',
                value: steps.toDouble(),
                min: 1,
                max: 16,
                divisions: 15,
                shown: '$steps',
                onChanged: comparison.busy
                    ? null
                    : (steps) => comparison.change(side, steps: steps.round()),
              ),
            if (comparison.canRead(side))
              Row(
                spacing: 16,
                children: [
                  if (reading)
                    FilledButton.icon(
                      onPressed: comparison.stop,
                      icon: const Icon(Icons.stop),
                      label: const Text('Stop'),
                    )
                  else
                    FilledButton.icon(
                      onPressed: comparison.busy ? null : onPlay,
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('Play'),
                    ),
                  Expanded(
                    child: _Result(
                      side: side,
                      loading: comparison.loading == side,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Delete the ${model.name} download',
                    onPressed: comparison.busy
                        ? null
                        : () => comparison.delete(model),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              )
            else
              _Download(comparison: comparison, model: model),
            if (error != null)
              SelectableText(
                error,
                style: TextStyle(color: theme.colorScheme.error),
              ),
          ],
        ),
      ),
    );
  }
}

/// "1.25×".
String asTimes(double value, int digits) => '${value.toStringAsFixed(digits)}×';

String _seconds(Duration duration) =>
    '${(duration.inMilliseconds / 1000).toStringAsFixed(1)} s';

/// How fast the audio was made, large, with what it is worked out from.
class _Result extends StatelessWidget {
  const _Result({required this.side, required this.loading});

  final Side side;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final times = side.timesRealTime;
    if (loading) return const Text('Loading the model…');
    if (times == null) return const SizedBox.shrink();
    final small = theme.textTheme.bodySmall;
    return Row(
      spacing: 12,
      children: [
        Text(asTimes(times, 1), style: theme.textTheme.headlineSmall),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                side.firstSound == null
                    ? 'real time'
                    : 'real time, first sound after '
                          '${_seconds(side.firstSound!)}',
                style: small,
              ),
              Text(
                '${_seconds(side.spoken)} of speech in '
                '${_seconds(side.madeIn)}',
                style: small,
              ),
              if (side.waited > Duration.zero)
                Text(
                  'Waited ${_seconds(side.waited)} for more audio',
                  style: small?.copyWith(color: theme.colorScheme.error),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Download extends StatelessWidget {
  const _Download({required this.comparison, required this.model});

  final Comparison comparison;
  final SpeechModel model;

  @override
  Widget build(BuildContext context) {
    final progress = comparison.downloads[model.id];
    // Kokoro's versions share their voices, so they take turns.
    final waits = comparison.downloads.keys.any(
      (id) => SpeechModel.all
          .where((other) => other.id == id)
          .any((other) => other.directory == model.directory),
    );
    String megabytes(int bytes) => (bytes / 1e6).ceil().toString();
    return Row(
      spacing: 16,
      children: [
        if (progress == null) ...[
          FilledButton.tonalIcon(
            onPressed: waits ? null : () => comparison.download(model),
            icon: const Icon(Icons.download),
            label: Text(
              'Download ${megabytes(comparison.missing[model.id] ?? model.bytes)} MB',
            ),
          ),
          Expanded(
            child: Text(
              'Licence: ${model.licence}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ] else ...[
          Expanded(child: LinearProgressIndicator(value: progress.fraction)),
          Text(
            '${megabytes(progress.received)} of '
            '${megabytes(progress.total)} MB',
          ),
          TextButton(
            onPressed: () => comparison.cancelDownload(model),
            child: const Text('Cancel'),
          ),
        ],
      ],
    );
  }
}

/// A labelled slider with its value beside it.
class SliderSetting extends StatelessWidget {
  const SliderSetting({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.shown,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String shown;
  final ValueChanged<double>? onChanged;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(width: 56, child: Text(label)),
      Expanded(
        child: Slider(
          value: value,
          min: min,
          max: max,
          divisions: divisions,
          label: shown,
          onChanged: onChanged,
        ),
      ),
      SizedBox(width: 48, child: Text(shown)),
    ],
  );
}

class _Picker<T> extends StatelessWidget {
  const _Picker({
    required this.label,
    required this.value,
    required this.values,
    required this.onChanged,
    this.details = const {},
  });

  final String label;
  final T value;
  final Map<T, String> values;

  /// More about each value, shown under it in the open list.
  final Map<T, String> details;
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) => InputDecorator(
    decoration: InputDecoration(
      labelText: label,
      border: const OutlineInputBorder(),
      isDense: true,
    ),
    child: DropdownButtonHideUnderline(
      child: DropdownButton<T>(
        value: value,
        isDense: true,
        isExpanded: true,
        itemHeight: null,
        menuWidth: details.isEmpty ? null : 440,
        menuMaxHeight: 560,
        selectedItemBuilder: (_) => [
          for (final name in values.values)
            Text(name, overflow: TextOverflow.ellipsis),
        ],
        onChanged: onChanged == null
            ? null
            : (value) {
                if (value != null) onChanged!(value);
              },
        items: [
          for (final MapEntry(:key, value: name) in values.entries)
            DropdownMenuItem(
              value: key,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name),
                    if (details[key] case final detail?)
                      Text(
                        detail,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
