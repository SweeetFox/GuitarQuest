# Built-in song charts: confidence notes

Every built-in chart is labelled in the app (the song's info card, plus an icon in the Songbook list):

| Label | Meaning | Songbook icon |
|---|---|---|
| **HIGH** | Well-known, widely agreed chords or riff | none |
| **MEDIUM** | The core progression or riff is right. Section order, rhythm or details are simplified | 👂 orange ear |
| **LOW** | Written from memory. Check it by ear | 👂 orange ear |
| **PLACEHOLDER** | I don't reliably know this song. It's a playable stand-in in a plausible key, **not the real chords** | ❓ red |

**How to fix any chart in about a minute:** open the song, tap **Replace chart from chord sheet…**, and paste the chords from your favourite chord site (chords above the lyrics, `H`/`Hm` notation works). Your imported audio, offset and scores are kept, and app updates won't overwrite your version. **Restore built-in chart** undoes it.

Lyrics are never bundled. Each section shows a `♪ Verse 1`-style marker. Pasting a chords-over-lyrics sheet brings in its lyrics too.

| Artist | Song | Confidence | Chart in the app | What to check by ear |
|---|---|---|---|---|
| Кино | Группа крови *(Unit 2)* | LOW | Am–C–Em–G throughout, 128 BPM | Verse vs. chorus chords, key |
| Кино | Звезда по имени Солнце *(Unit 1)* | LOW | Chord-tone riff over Am–C–Dm–G | Chords are likely close (medium). **The intro melody is a stand-in, not the real riff.** It needs a tab transcription |
| Кино | Пачка сигарет | PLACEHOLDER | Am–F–C–G / F–G–Am | Everything |
| Кино | Кукушка | PLACEHOLDER | Am–C–G–Am / Am–F–C–G | Everything |
| Нервы | Кофе мой друг *(Unit 2)* | LOW | Em–C–G–D | Progression and key |
| Нервы | Батареи | PLACEHOLDER | Am–F–C–G | Everything |
| Нервы | Вороны | PLACEHOLDER | Em–G–D–A / C–G–D–Em | Everything |
| Сметана band | Воха и Лёха | PLACEHOLDER | E5–A5–B5–A5 punk | Everything |
| Сметана band | Конструкторы | PLACEHOLDER | A5–F5–C5–G5 | Everything |
| Сметана band | Запой | PLACEHOLDER | D5–A5–B5–G5 | Everything |
| Пошлая Молли | Нон стоп *(Unit 3)* | PLACEHOLDER | A5–F5–C5–G5 | Everything |
| Пошлая Молли | Типичная вечеринка с бассейном | PLACEHOLDER | E5–C5–G5–D5 | Everything |
| Пошлая Молли | Любимая песня твоей сестры | PLACEHOLDER | Am–F–C–G + power-chord chorus | Everything |
| Агата Кристи | Как на войне *(Unit 4)* | LOW | Bm–G–D–A | Progression and key |
| Агата Кристи | Опиум для никого | PLACEHOLDER | Am–Dm–E–Am | Everything |
| Агата Кристи | Сказочная тайга | PLACEHOLDER | Am–G–F–E / Am–F–C–G | Everything |
| Nirvana | About a Girl *(Unit 2)* | MEDIUM | Em ↔ G verse riff as strums | Chorus/bridge chords aren't charted separately |
| Nirvana | Smells Like Teen Spirit *(Unit 3)* | HIGH | F5–Bb5–Ab5–Db5, palm-muted verses | Only the strum rhythm (the real one has ghost mutes) |
| Nirvana | Come As You Are *(Unit 1, new)* | MEDIUM | Main riff, **Whole Step Down** tuning | End of the 2nd bar of the riff. Chorus chords replaced by the riff |
| Nirvana | Polly *(Unit 3, new)* | MEDIUM | G5–D5–Bb5–C5 | Chord lengths |
| Deftones | Change (In the House of Flies) *(Unit 4)* | LOW | Drop D one-finger shapes | Real tuning is likely lower; progression |
| Deftones | My Own Summer (Shove It) | PLACEHOLDER | Drop D chug | Everything |
| Deftones | Be Quiet and Drive (Far Away) | PLACEHOLDER | Drop D D5–A5–G5–F5 | Everything |
| The Smiths | There Is a Light That Never Goes Out *(Unit 4)* | LOW | F–G–Am–C | Verse vs. chorus |
| The Smiths | How Soon Is Now? | LOW | F#5 drone with A5/B5, F#m–A–B | Original is a tremolo/slide part and doesn't suit strum grading |
| The Smiths | Heaven Knows I'm Miserable Now | PLACEHOLDER | G–Em–C–D | Everything |
| Radiohead | Creep *(Unit 4)* | HIGH | G–B–C–Cm | Arpeggio vs. strum feel |
| Radiohead | Karma Police *(Unit 2, new)* | MEDIUM | Am–D–G–Am verse, C–D–G chorus | Chorus and the "For a minute there…" ending |
| Radiohead | No Surprises | LOW | F–Dm–Am–Bb | Original is picked arpeggios |
| Pixies | Where Is My Mind? *(Unit 3)* | HIGH | E–C#m–G#–A as power chords | Nothing (full chords sound closer) |
| Pixies | Here Comes Your Man | LOW | E–C#m–A–B | Verse/chorus chords |
| Pixies | Debaser | PLACEHOLDER | D5–A5–B5–G5 | Everything |
| The White Stripes | Seven Nation Army *(Unit 1)* | HIGH | A-string riff E E G E D C B | Exact rhythm |
| The White Stripes | Fell in Love with a Girl | PLACEHOLDER | B5–E5–A5–F#5 | Everything |
| The White Stripes | The Hardest Button to Button | PLACEHOLDER | B5–G5–A5 stomps | Everything (the real part is a single-note riff) |

All BPMs are approximate. Set the exact tempo with `{tempo: …}` when you replace a chart, or line up imported audio with **Audio offset**.

**Tunings:** charts only use presets that are in the Tuner: Standard, Drop D, Half-Step Down, and the new **Whole Step Down** (D G C F A D). Every chord used has a voicing in `ChordLibrary` (new: F#, F#m, Gm, Bb, F#5, Eb5). Any other chord name from a pasted sheet gets a generated barre shape. `CatalogTests` checks all of this.
