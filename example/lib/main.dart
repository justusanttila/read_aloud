import 'dart:io';

import 'package:local_speech/local_speech.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'comparison.dart';
import 'passages.dart';
import 'side_card.dart';
import 'story_field.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final support = await getApplicationSupportDirectory();
  final pronouncers = await EnglishPronouncer.loadAll();
  final store = ModelStore(Directory(p.join(support.path, 'voices')));
  runApp(ComparisonApp(comparison: Comparison(store, pronouncers)));
}

class ComparisonApp extends StatelessWidget {
  const ComparisonApp({super.key, required this.comparison});

  final Comparison comparison;

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness brightness) => ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF3B6E8F),
        brightness: brightness,
      ),
    );
    return MaterialApp(
      title: 'Voice comparison',
      debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      home: ComparisonPage(comparison: comparison),
    );
  }
}

class ComparisonPage extends StatefulWidget {
  const ComparisonPage({super.key, required this.comparison});

  final Comparison comparison;

  @override
  State<ComparisonPage> createState() => _ComparisonPageState();
}

class _ComparisonPageState extends State<ComparisonPage> {
  late final _story = StoryController(
    widget.comparison.pronouncer,
    text: passages.values.first,
  );
  final _storyFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    widget.comparison.addListener(_follow);
  }

  void _follow() {
    _story.pronouncer = widget.comparison.pronouncer;
    final spoken = widget.comparison.spoken;
    _story.spoken = spoken == null ? null : (spoken.start, spoken.end);
  }

  @override
  void dispose() {
    widget.comparison.removeListener(_follow);
    _story.dispose();
    _storyFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.comparison, _story]),
    builder: (context, _) {
      final comparison = widget.comparison;
      final [a, b] = comparison.sides;
      final canPlay = _story.text.trim().isNotEmpty && !comparison.busy;
      void play(List<Side> order) => comparison.play(_story.text, order);

      final cards = [
        for (final side in comparison.sides)
          SideCard(
            comparison: comparison,
            side: side,
            onPlay: () => play([side]),
          ),
      ];
      return Scaffold(
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, window) {
              final wide = window.maxWidth >= 1000;
              final controls = [
                ...cards,
                Row(
                  spacing: 12,
                  children: [
                    OutlinedButton.icon(
                      onPressed:
                          canPlay &&
                              comparison.canRead(a) &&
                              comparison.canRead(b)
                          ? () => play([a, b])
                          : null,
                      icon: const Icon(Icons.compare_arrows),
                      label: const Text('Play A, then B'),
                    ),
                    if (comparison.busy)
                      TextButton(
                        onPressed: comparison.stop,
                        child: const Text('Stop'),
                      ),
                    const Spacer(),
                    _Threads(comparison: comparison),
                  ],
                ),
                SliderSetting(
                  label: 'Pauses',
                  value: comparison.pauses,
                  min: 0.5,
                  max: 2,
                  divisions: 30,
                  shown: asTimes(comparison.pauses, 2),
                  onChanged: comparison.busy ? null : comparison.setPauses,
                ),
                _Unsure(
                  pronunciation: _story.pronunciation,
                  onPick: (start, end) {
                    _story.select(start, end);
                    _storyFocus.requestFocus();
                  },
                ),
              ];
              final story = _Story(
                controller: _story,
                focusNode: _storyFocus,
                locked: comparison.busy,
              );
              return Padding(
                padding: const EdgeInsets.all(16),
                child: wide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 16,
                        children: [
                          Expanded(child: story),
                          SizedBox(
                            width: 520,
                            child: ListView.separated(
                              itemCount: controls.length,
                              itemBuilder: (_, i) => controls[i],
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 16),
                            ),
                          ),
                        ],
                      )
                    : ListView(
                        children: [
                          SizedBox(height: 360, child: story),
                          for (final control in controls) ...[
                            const SizedBox(height: 16),
                            control,
                          ],
                        ],
                      ),
              );
            },
          ),
        ),
      );
    },
  );
}

/// The passages to pick from, over the text itself.
class _Story extends StatelessWidget {
  const _Story({
    required this.controller,
    required this.focusNode,
    required this.locked,
  });

  final StoryController controller;
  final FocusNode focusNode;

  /// While a voice reads, so its place in the text stays right.
  final bool locked;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 12,
    children: [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final MapEntry(key: name, value: text) in passages.entries)
            ChoiceChip(
              label: Text(name),
              selected: controller.text == text,
              onSelected: locked ? null : (_) => controller.text = text,
            ),
          ActionChip(
            avatar: const Icon(Icons.clear, size: 18),
            label: const Text('Your own text'),
            onPressed: locked
                ? null
                : () {
                    controller.clear();
                    focusNode.requestFocus();
                  },
          ),
        ],
      ),
      Expanded(
        child: TextField(
          controller: controller,
          focusNode: focusNode,
          readOnly: locked,
          expands: true,
          maxLines: null,
          textAlignVertical: TextAlignVertical.top,
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(height: 1.6),
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            hintText: 'Type or paste anything, such as a translated chapter.',
          ),
        ),
      ),
    ],
  );
}

class _Threads extends StatelessWidget {
  const _Threads({required this.comparison});

  final Comparison comparison;

  @override
  Widget build(BuildContext context) => Tooltip(
    message:
        'How much of the processor both sides use. One or two threads give '
        'a rough idea of a slower device.',
    child: DropdownButton<int?>(
      value: comparison.threads,
      underline: const SizedBox.shrink(),
      onChanged: comparison.busy ? null : comparison.setThreads,
      items: [
        const DropdownMenuItem(child: Text('All threads')),
        for (final count in threadChoices)
          DropdownMenuItem(
            value: count,
            child: Text(count == 1 ? '1 thread' : '$count threads'),
          ),
      ],
    ),
  );
}

/// The words the dictionary lacks: those Kokoro guesses and those it skips.
class _Unsure extends StatelessWidget {
  const _Unsure({required this.pronunciation, required this.onPick});

  final Pronunciation pronunciation;
  final void Function(int start, int end) onPick;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.titleSmall;
    final Pronunciation(:guessed, :unread, wordCount: total) = pronunciation;
    if (total == 0) return const SizedBox.shrink();
    final known = total - guessed.length - unread.length;
    if (known == total) {
      return Text('The dictionary has every word.', style: style);
    }
    final covered = (100 * known / total).toStringAsFixed(1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Text('The dictionary has $covered% of the text.', style: style),
        if (guessed.isNotEmpty) ...[
          const Text('Kokoro guesses these from their spelling:'),
          _Words(
            words: [
              for (final word in guessed)
                (word.text, word.start, word.end, word.symbols),
            ],
            onPick: onPick,
          ),
        ],
        if (unread.isNotEmpty) ...[
          Text(
            unread.any((word) => word.reason == UnreadReason.number)
                ? 'Kokoro skips these. Numbers aren’t read yet:'
                : 'Kokoro skips these:',
          ),
          _Words(
            words: [
              for (final word in unread)
                (word.text, word.start, word.end, null),
            ],
            onPick: onPick,
          ),
        ],
      ],
    );
  }
}

/// Each word once, with how often it comes up. Pressing one selects it in
/// the text, and resting on it shows the sounds it is read with.
class _Words extends StatelessWidget {
  const _Words({required this.words, required this.onPick});

  /// The word, its place, and its sounds if it has any.
  final List<(String, int, int, String?)> words;
  final void Function(int start, int end) onPick;

  @override
  Widget build(BuildContext context) {
    final counts = <String, int>{};
    for (final (text, _, _, _) in words) {
      counts.update(text, (count) => count + 1, ifAbsent: () => 1);
    }
    final shown = <String>{};
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (text, start, end, symbols) in words)
          if (shown.add(text))
            ActionChip(
              visualDensity: VisualDensity.compact,
              tooltip: symbols,
              label: Text(counts[text] == 1 ? text : '$text  ${counts[text]}'),
              onPressed: () => onPick(start, end),
            ),
      ],
    );
  }
}
