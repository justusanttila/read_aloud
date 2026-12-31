# read_aloud

A Flutter package that reads English text aloud. With a voice on the device it
needs no server, no API key, and no connection once the voice is downloaded;
with one from a service, the user's own key. It knows nothing about
books, chapters or scripts; an app gives it text and gets audio back, one
sentence at a time, with where each sentence stands in the text.

## Voices on the device

| Model | Download | Reads | Licence |
| --- | --- | --- | --- |
| Kokoro | 340 MB | Sound symbols, looked up in the dictionary | Apache 2.0 |
| Kokoro, compressed | 107 MB | The same | Apache 2.0 |
| Phonon | 176 MB | Plain text | Apache 2.0 |
| Phonon, compressed | 95 MB | The same | Apache 2.0 |
| Pocket TTS | 322 MB | Plain text | CC BY 4.0 |
| Supertonic 3, 5 steps | 401 MB | Plain text | OpenRAIL-M |
| Chatterbox Turbo, 4-bit | 726 MB | Plain text | MIT |

Kokoro has 20 American and 8 British voices, each looked up in the dictionary
of its own accent. Every voice has a `description` of what it sounds like.

Phonon also reads in a voice of the user's own: `ModelStore.addVoice` takes the
file that its makers' [studio](https://studio.gradium.ai) gives for a voice
designed or cloned there ("Download for Phonon").

Phonon's 4.5M, 6.8M and 13M models are smaller and faster, but their licence
(CC BY-NC) keeps them out of apps that earn money, and there is no ONNX
version of them.

Compressed Kokoro is a smaller download, not a faster voice: on the processors
tried so far it was slower than the full one. Compressed Phonon was a little
faster. An app that offers Supertonic has to
make the licence's use restrictions part of its own terms, give its users the
licence (it is downloaded with the model) and label the audio as made by a
machine.

Phonon has 42 English voices, 12 of them characters such as an old wizard. It
changes pace only between 0.78 and 1.25 times the usual: hurried more, it
started to lose words. This is the 31M model; its makers' larger ones may not be
used commercially. It takes text and not sound symbols, so word readings have no
effect on it.

Pocket TTS has 23 voices: 19 of its makers', four of them audiobook readers,
and four of Kokoro's that it copies. It has no speed setting, and word readings
have no effect on it either. An app that offers it has to name Kyutai, its
makers, and must not use it to pass for a real person. Two more of the makers'
English voices, Cosette and Jean, are left out, as their recordings may not be
used commercially.

Pocket TTS can also copy a voice from a recording of 4 to 12 seconds, on the
device. `ModelStore.downloadCopier` gets the part that listens (40 MB,
[KevinAHM's ONNX export](https://huggingface.co/KevinAHM/pocket-tts-onnx),
CC BY 4.0), `readRecording` opens a WAV or MP3 file, and `copyVoice` makes the
voice, which is then used and removed like Phonon's own ones. It gives back what
it heard (at most 0.3 MB), from which `buildVoice` makes the same voice
on another device, without the 40 MB. The recording isn't kept. Kyutai forbids copying anyone's voice without their consent, so an
app has to ask for that.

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

Only Kokoro needs the pronouncers. Their dictionary isn't part of the package,
so that apps with other voices don't carry its 5.7 MB: an app with Kokoro
copies `example/assets/english` and lists it among its own assets.

Short sentences of a paragraph are read together, so one piece of audio can
cover a few of them. Phonon reads them well alone: with it each sentence, and
each part up to a colon, a dash or an ellipsis, is a piece of its own, and no
rest has to be looked for in the sound. Pocket TTS is a storyteller
(`readsPassages`): it reads up to about 200 letters at once and rests by
itself, and its audio is cut back into sentences, so the app still knows where
the voice is. It starts with short pieces, so that nothing has to be
waited for.

The rests at full stops, ellipses, dashes and paragraphs are set in
`lib/src/rests.dart`, as the models rest about as long at each. `pauses` makes
them all longer or shorter.

Novels put """stacked quotes""" around what several people say at once, or
write "(4 people)" beside usual ones, which isn't read out. The voice reads
that up to three times, each time a little differently and a little higher or
lower, and the readings are heard together. A service is asked once, and only
the pitch differs.

Words the dictionary lacks are guessed. An app can do better with a language
model: `unknownWordsIn` finds them, `readingInstructions` and `askForReadings`
make the question, and `readingsFrom` takes from the answer what Kokoro can
say. The app makes the call and keeps the result, and hands it to the
pronouncers in a `WordReadings`, which they follow as it changes.
`readingOfRespelling` reads what a person wrote, as "shee-roh-GAH-nay".

Supertonic refines its sound in steps, 5 unless `read` is given another number
of `steps`: more take longer and sound cleaner. Kokoro has none.

`SpeechPlayer` plays the sentences without gaps while the next ones are made,
and says which one the voice is at. `wavBytes` makes a WAV file instead. The
player needs no codecs, so an app that plays nothing else with flutter_soloud
can leave them out of its build, as `example/pubspec.yaml` does.

A word that any voice says wrong can be written out in plain letters:
`RespellingMaker(maker, Respellings({'Omui': 'oh-moo-ee'}))` reads "Omui-sama"
and "Omui's" that way too. Phonon and Pocket TTS stumble over different words, so
a spelling that helps one may not suit the other; Pocket also needs the
syllables kept apart (`joined: model.joinsSyllables`). Put it around the maker of a `SpeechMemory`.

`SpeechMemory` keeps the last ten minutes or so of audio, so that going back
in the text needs no waiting: read from `memory.over(engine, name: ...)`.

## Voices from a service

```dart
const service = OnlineSpeechService.openRouter; // or venice
final models = await OnlineSpeechModel.of(service); // needs no key
final speech = OnlineSpeech(service, models.first, apiKey: key);
SpeechReader(speech, atOnce: 3).read(text, voice: models.first.voices.first.id);
```

The text read is sent to the service, a sentence at a time, and the user pays
it. An app has to say both. Models that need a recording to copy are left out,
as are voices whose names say they read another language.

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
  `kokoro/`, `phonon/`, `pocket/`, `supertonic/` and `chatterbox/` are behind
  it.
- `lib/src/reader.dart`: a text of any length, sentence by sentence.
- `lib/src/english/`: cutting into sentences, the dictionary, the lookup that
  turns words into Kokoro's sound symbols, and the guesser for words the
  dictionary lacks: rules for Japanese names, two known words put together,
  and a small network for the rest.
- `lib/src/files/`: the models with their checksums, and their download.
- `lib/src/online/`: the services, their models and prices, and reading the
  audio they send.
- `lib/src/runtime/`: the only code that names the ONNX plugin.

## Not there yet

Abbreviations other than titles, and words like "read" whose
sound depends on the sentence. No espeak-ng: it is GPL, and nothing that
contains it may be added.

The dictionary is [Misaki](https://github.com/hexgrad/misaki)'s, Apache 2.0
(`example/assets/english/LICENSE-misaki.txt`); the lookup follows its rules.
The guesser's network is the one Misaki falls back on,
[graphemes_to_phonemes_en_us](https://huggingface.co/PeterReid/graphemes_to_phonemes_en_us)
(and `_en_gb` for British)
by Peter Reid, Apache 2.0, packed by `tool/pack_guesser.py`.
Supertonic's text rules follow
[its own example code](https://github.com/supertone-inc/supertonic), MIT.
Phonon runs from [a conversion to ONNX](https://huggingface.co/ai-ecoverse/phonon-31m-en-ONNX).
Five of the voices are missing there and come from
[the makers](https://huggingface.co/gradium/phonon-voices);
`assets/phonon/voice_weights.bin` is the part of the model that prepares them.
Pocket TTS runs from
[a conversion to ONNX](https://huggingface.co/theoracleguy/pocket-tts-onnx-v2)
too, whose file says that the model's memory has one fixed size. The engine
changes that in the downloaded file when it first opens it (`letMemoryVary`),
which makes it about a third faster. The voices are from
[the makers](https://huggingface.co/kyutai/pocket-tts-without-voice-cloning)
and, for Kokoro's,
[from others](https://huggingface.co/lineofflight/pocket-tts-kokoro-voices).

## License

The code is MIT: see [LICENSE](LICENSE). The files made by others keep their
own licence, Apache 2.0: `assets/phonon/voice_weights.bin`
(`assets/phonon/LICENSE-phonon.txt`), and the dictionary and guesser in
`example/assets/english` (`LICENSE-misaki.txt` there). The voice models aren't
part of the package; each is downloaded from its makers' or converters' pages
under the licence in the table above.
