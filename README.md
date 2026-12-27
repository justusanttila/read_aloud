# local_speech

A Flutter package that reads English text aloud on the device: no server, no
API key, and no connection once a voice is downloaded. It knows nothing about
books, chapters or scripts; an app gives it text and gets audio back, one
sentence at a time, with where each sentence stands in the text.

## Voices

| Model | Download | Reads | Licence |
| --- | --- | --- | --- |
| Kokoro | 336 MB | Sound symbols, looked up in the dictionary | Apache 2.0 |
| Kokoro, compressed | 103 MB | The same | Apache 2.0 |
| Supertonic 3, 5 steps | 401 MB | Plain text | OpenRAIL-M |

Compressed is a smaller download, not a faster voice: on the processors tried
so far it was slower than the full one. An app that offers Supertonic has to
make the licence's use restrictions part of its own terms, give its users the
licence (it is downloaded with the model) and label the audio as made by a
machine.

## Use

```dart
final store = ModelStore(directory);
await store.download(SpeechModel.kokoro).drain<void>();

final engine = await SpeechEngine.open(
  SpeechModel.kokoro,
  store,
  pronouncer: EnglishPronouncer(await EnglishDictionary.load()),
);
final sentences = SpeechReader(engine).read(text, voice: 'af_heart');
await for (final sentence in sentences) {
  // sentence.audio, sentence.start, sentence.end, sentence.pauseAfter
}
```

Playing the audio is the app's part; `wavBytes` makes a WAV file of it.

## Comparison app

`example/` is a desktop app that reads the same text with two voices side by
side, shows how fast each one made its audio, and marks the words the
dictionary lacks, which Kokoro skips for now.

```
cd example
flutter run --release -d windows
```

Use `--release`: speeds in a debug build are too low. The *Build the
comparison app* workflow makes a copy that needs no Flutter.

## What is where

- `lib/src/speech_engine.dart`: the one interface to every model;
  `kokoro/` and `supertonic/` are behind it.
- `lib/src/reader.dart`: a text of any length, sentence by sentence.
- `lib/src/english/`: cutting into sentences, the dictionary, and the lookup
  that turns words into Kokoro's sound symbols.
- `lib/src/files/`: the models with their checksums, and their download.
- `lib/src/runtime/`: the only code that names the ONNX plugin.

## Not there yet

Numbers, abbreviations other than titles, words like "read" whose sound
depends on the sentence, and a guess for words the dictionary lacks. No
espeak-ng: it is GPL, and nothing that contains it may be added.

The dictionary is [Misaki](https://github.com/hexgrad/misaki)'s, Apache 2.0
(`assets/english/LICENSE-misaki.txt`); the lookup follows its rules.
Supertonic's text rules follow
[its own example code](https://github.com/supertone-inc/supertonic), MIT.
