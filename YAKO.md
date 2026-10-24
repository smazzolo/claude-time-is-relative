# Yako v2

Aggiunte del 24 ottobre 2026, sopra Yako v1 (tag `yako-v2`).

- **Dashboard.** Una finestra con la storia di tutti i task dell'indice di task-eta:
  - in cima, task, ore, stime azzeccate e serie migliore;
  - gli esiti con i timbri e stima contro tempo reale (scala logaritmica);
  - ore per giorno, tempo per progetto e per modello;
  - la mappa di giorni e orari;
  - lo storico con la ricerca e il link alla chat.

  Si sceglie il periodo: 7 giorni, 30 giorni o tutto. Si apre col doppio clic sull'intestazione del pannello o della tendina, dalla rotellina e dal menu TaskETA (⌘D). Legge l'indice solo quando la apri e lo libera quando la chiudi.
- **Impostazioni** in una finestra loro, dal menu TaskETA (⌘,), dalla rotellina e dalla dashboard. Il menu ha anche Modifica (copia e incolla) e Finestra.
- **Il pannello scorre** con trackpad e rotella e mostra tutte le sessioni dell'ultima ora. Non c'è più "Altri 5".
- **Pannello corto.** Un clic sull'intestazione lo riduce a "▶ in corso  ✓ fatti" (più la manina se un task ti aspetta), senza tempi; un altro clic lo riapre. Lampeggia di verde quando un task finisce e di arancio quando Claude ti aspetta.
- **La festa anche nella barra dei menu.** Per qualche secondo il box diventa il timbro dell'esito ("🤌 Dai che ci siamo  stima centrata"), perché l'animazione nella riga si vede solo con la lista a vista.
- **Easter egg.** Il pallino di "in corso" è cliccabile e pulsa più veloce a ogni clic. Al 10° schizza e rimbalza per tutto il box; al 69° partono 69 pallini.
- **Minigolf** (v2.1). Al 101° clic sul pallino partono 101 pallini, la voce del Mac dice "Oh yeah! John Cena!" e il minigolf si sblocca per sempre.
  - Tieni premuto il pallino e tira, come una fionda: la linea di tiro è verde, gialla o rossa secondo la potenza.
  - Quando lasci, la pallina parte, rimbalza sui bordi della lista e rallenta. Dove c'era il pallino resta una buca con la bandierina.
  - Se la pallina ripassa sulla buca: fuochi d'artificio su tutta la lista, "⛳ Hole in one!" (o "Buca in N") e di nuovo John Cena.
  - Se no, si ferma e la ritiri da lì. Lasciata ferma per un minuto e mezzo torna a essere il pallino.
- **Tiri di sponda** (v2.2). Ogni rimbalzo sui bordi in un tiro è una sponda, e più sponde prima della buca fanno più festa.
  - Buca diretta: fuochi, "⛳ Hole in one!", fanfara breve e "Oh yeah! John Cena!" cantato dalla voce Good News.
  - 1–2 sponde: "⛳ Di sponda!" / "⛳ 2 sponde!", due ondate di fuochi, 30 pallini, fanfara più lunga e Superstar che canta "Oh yeah! Oh yeah!".
  - 3 o più sponde: "🔥 3 SPONDE! 🔥" che trema, tre ondate di fuochi, coriandoli, 101 pallini, la fanfara grande e tre "Oh yeah!" con la risata di Jester.
  - La fanfara è un arpeggio generico creato dall'app. L'audio vero di John Cena non è incluso perché è protetto da copyright. Puoi però mettere un tuo `john-cena.mp3` (o m4a, wav, aiff) in `~/.claude/task-eta/sounds`: si sente al posto delle voci, due volte con 3 sponde. Nelle impostazioni ci sono "Cartella dei suoni" e "Prova l'esultanza".
- **Vetro "regular" per il pannello:** più luminoso. Il "clear" sembrava spento.

# Yako v1

La versione di task-eta usata da Starcks, sul branch `starcks`, partita dal commit `2fa316e` dell'originale (24 ottobre 2026). Il motore delle stime è quello di Dino, toccato solo per renderlo più veloce. Tutto il resto riguarda il widget (`widget/`).

## Il widget

**Interfaccia**
- In italiano: "in corso", "ti aspetta", "fatto", "stima", "reale".
- Una riga per sessione. Le richieste precedenti si aprono con un clic e sono unite da una linea.
- Sforamento scritto chiaro ("+10 min oltre la stima (×6)", su una pillola leggibile) e righe diagonali sulla parte della barra oltre la stima.
- Barre sfumate con un riflesso in alto. I trattini della stima non tagliano più il testo.
- Pannello sulla scrivania in Liquid Glass trasparente (macOS 26), appena velato.
- Clic sul titolo: apre la chat nell'app Claude (`claude://code/continue?session=local_…`).
- "fatto" toglie dalla lista una sessione finita, con un suono.
- Impostazioni dietro la rotellina, in tre gruppi: dove vederli, avvisi, privacy.

**Barra dei menu**
- Un box colorato con prompt in corso, prompt finiti nell'ultima ora e il tempo di quello che dura di più: "▶ 3  ✓ 2  ⏱ 12m04s".
- Il colore segue il prompt più lungo: verde in tempo, arancio oltre la stima, rosso oltre la forbice, grigio quando non gira niente. Una manina arancio quando un task ti aspetta.
- La tendina si apre anche lasciando il puntatore sul simbolo, si richiude quando ti allontani e scorre.

**Animazioni di fine task** (3,5 secondi nella riga, solo il timbro con "Riduci movimento")

| Esito | Animazione | Timbro |
|---|---|---|
| entro l'8% della stima | fuochi d'artificio | 🤌 Dai che ci siamo |
| sotto la forbice | un razzo con scintille | 🦵 C'hai quella gamba lì |
| dentro la forbice | coriandoli | 🎉 GG |
| oltre la forbice | fiamme dal fondo | 🔥 This is fine, con di lato 🦖 Dino Gay |

**Avvisi**
- Quando un task finisce (con l'emoji dell'esito) e quando Claude ti aspetta. Si sceglie se riceverli con il widget a vista (la base), sempre o mai.
- macOS rifiuta le notifiche di sistema a un'app firmata ad hoc, com'è questa quando la compili sul Mac. Per questo l'app mostra le sue: un riquadro di vetro in alto a destra che con un clic apre la chat. Usa quelle di macOS solo se le sono permesse.

**Bug corretto**
- Una sessione cancellata nell'app restava "in corso" all'infinito e faceva correre il tempo. Ora un task il cui transcript non esiste più sparisce dalla lista dopo due minuti.

## Prestazioni

Misure fatte su un Mac con macOS 26.4:

| | prima | Yako v1 |
|---|---|---|
| CPU del widget, a riposo | 2–7,7% | 0,0–0,2% |
| Memoria del widget | ~27 MB | ~20–30 MB |
| Hook a ogni prompt | 0,17 s | ~0,13 s |

- La tendina chiusa non si ricalcola più. Il pannello nascosto o coperto da finestre va in pausa su una copia ferma della lista.
- Il pannello si ridimensiona solo quando cambia davvero il contenuto, non a ogni secondo.
- L'orologio batte ogni secondo solo se un task è in corso, altrimenti ogni 15 secondi.
- I file live e le sessioni dell'app si rileggono solo se sono cambiati. Le icone della barra dei menu si creano una volta sola.
- Nell'hook, `guess_category` cerca le parole chiave in un insieme di prefissi invece di scorrere ogni parola: stesse categorie su tutti i task dell'indice, 4 volte più veloce.

## Compilare e provare

```bash
./widget/build.sh
./widget/build/TaskETA.app/Contents/MacOS/TaskETA --selftest
./widget/build/TaskETA.app/Contents/MacOS/TaskETA --snapshot panel.png --dark --celebrate
```

Per installarla, copia `widget/build/TaskETA.app` in `~/Applications` (dopo aver chiuso quella in esecuzione) e aprila.

Interruttori per i test: `TASKETA_DEBUG_REGULAR=1` (icona nel Dock, così gli strumenti che vedono solo le app normali possono fotografarla), `TASKETA_DEBUG_CELEBRATE=1` (le quattro animazioni ogni 5 secondi), `TASKETA_DEBUG_TOAST=1` (un avviso di ogni tipo all'avvio).
