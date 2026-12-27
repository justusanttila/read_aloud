# local_speech

A Flutter package that reads English text aloud on the device: no server, no
API key, and no connection once a voice is downloaded. It knows nothing about
books, chapters or scripts; an app gives it text and gets audio back, one
sentence at a time, with where each sentence stands in the text.

## Voices

| Model | Download | Reads | Licence |
| --- | --- | --- | --- |
| Kokoro | 340 MB | Sound symbols, looked up in the dictionary | Apache 2.0 |
| Kokoro, fp16 | 180 MB | The same | Apache 2.0 |
| Kokoro, compressed | 107 MB | The same | Apache 2.0 |
| Supertonic 3, 5 steps | 401 MB | Plain text | OpenRAIL-M |
| Chatterbox Turbo, 4-bit | 726 MB | Plain text | MIT |

Kokoro has 20 American and 8 British voices, each looked up in the dictionary
of its own accent. Every voice has a `description` of what it sounds like.

The fp16 version is the full one with its weights stored at half precision, as
fast and hardly different to hear. The published half precision file goes
silent in about one sentence in twelve when it is run as it is, so the
calculation comes with this package (`tool/make_half_kokoro.py`) and only the
weights are taken from the download.

Compressed is a smaller download, not a faster voice: on the processors tried
so far it was slower than the full one. An app that offers Supertonic has to
make the licence's use restrictions part of its own terms, give its users the
licence (it is downloaded with the model) and label the audio as made by a
machine.

Chatterbox reads in the voice of a recording, has no speed setting, and acts
out `[laugh]`, `[sigh]` and the like. It is slower than playback on the
processors tried so far. Its makers' own code marks the audio with a watermark
that can't be heard; this package doesn't.

## Use

```dart
final store = ModelStore(directory);
await store.download(SpeechModel.kokoro).drain<void>();

final engine = await SpeechEngine.open(
  SpeechModel.kokoro,
  store,
  pronouncers: await EnglishPronouncer.loadAll(),
);
final sentences = SpeechReader(engine).read(text, voice: 'af_heart');
await for (final sentence in sentences) {
  // sentence.audio, sentence.start, sentence.end, sentence.pauseAfter
}
```

Short sentences of a paragraph are read together, so one piece of audio can
cover a few of them.

The rests at full stops, ellipses, dashes and paragraphs are set in
`lib/src/rests.dart`, as the models rest about as long at each. `pauses` makes
them all longer or shorter.

Supertonic refines its sound in steps, 5 unless `read` is given another number
of `steps`: more take longer and sound cleaner. Kokoro has none.

Playing the audio is the app's part; `wavBytes` makes a WAV file of it.

## Comparison app

`example/` is a desktop app that reads the same text with two voices side by
side, shows how fast each one made its audio, and marks the words the
dictionary lacks, which Kokoro guesses.

```
cd example
flutter run --release -d windows
```

Use `--release`: speeds in a debug build are too low. The *Build the
comparison app* workflow makes a copy that needs no Flutter.

## What is where

- `lib/src/speech_engine.dart`: the one interface to every model;
  `kokoro/`, `supertonic/` and `chatterbox/` are behind it.
- `lib/src/reader.dart`: a text of any length, sentence by sentence.
- `lib/src/english/`: cutting into sentences, the dictionary, the lookup that
  turns words into Kokoro's sound symbols, and the guesser for words the
  dictionary lacks: rules for Japanese names, two known words put together,
  and a small network for the rest.
- `lib/src/files/`: the models with their checksums, and their download.
- `lib/src/runtime/`: the only code that names the ONNX plugin.

## Not there yet

Numbers, abbreviations other than titles, and words like "read" whose
sound depends on the sentence. No espeak-ng: it is GPL, and nothing that
contains it may be added.

The dictionary is [Misaki](https://github.com/hexgrad/misaki)'s, Apache 2.0
(`assets/english/LICENSE-misaki.txt`); the lookup follows its rules.
The guesser's network is the one Misaki falls back on,
[graphemes_to_phonemes_en_us](https://huggingface.co/PeterReid/graphemes_to_phonemes_en_us)
(and `_en_gb` for British)
by Peter Reid, Apache 2.0, packed by `tool/pack_guesser.py`.
Supertonic's text rules follow
[its own example code](https://github.com/supertone-inc/supertonic), MIT.
