# Il campo: il gioco delle stime a livelli

Proposta di progetto, 24 ottobre 2026. Niente di questo è ancora costruito: qui c'è la struttura, da fare un pezzo alla volta. La skill `/tasketa-gioco` la ricorda, dice a che buca sei e aggiorna la mappa.

Legenda: **[c'è già]** esiste oggi nell'app · **[cambia]** esiste ma cambia · **[nuovo]** da fare.

## L'idea in quattro righe

- Ogni task con la stima di Claude è un colpo, come oggi. **[c'è già]**
- I **punti** ti portano fino al green della buca. Le **prove** mettono la palla in buca. **[nuovo]**
- Ogni buca chiusa ti dà un **potere**: qualcosa che cambia come si gioca o come si vede. **[nuovo]**
- Le **buche fatte** aprono campi nuovi nel minigolf: il ghiaccio a 200, il biliardo a 888. **[nuovo]**

I punti misurano quanto giochi, le prove quanto giochi bene. Così con 50 o 90 buche al giorno non si sale solo di quantità: per andare avanti servono stime più affidabili.

## Cosa resta com'è [c'è già]

| Esito della stima | Buca | Gemma | Punti |
|---|---|---|---|
| entro l'8% della stima | Hole in one | diamante | 300 |
| più veloce della forchetta | Birdie | zaffiro | 150 |
| dentro la forchetta | Par | smeraldo | 100 |
| oltre la forchetta | Bogey | sasso | 0 |

- +25 punti per ogni gemma di fila prima, fino a +250.
- Giri da 18 buche. Il giro contro il par come nella Touch Bar: hole in one −2, birdie −1, par 0, bogey +1.
- I nove nomi dei livelli, da Principiante a Leggenda del green: diventano le nove buche del campo.
- Il minigolf dietro il pallino, con par 3, punti, serie, sfida e traguardi.

## Il campo: 9 buche in 3 zone

Il titolo che hai è il nome dell'ultima buca chiusa. Le prove valgono quando le fai, anche prima di arrivare a quella buca: una prova fatta resta fatta.

Due parole nuove:
- **disastro**: un task che dura più di 5 volte la sua stima (stima 2 min, reale oltre 10);
- **al 70%**: una giornata con almeno il 70% di gemme, il "fine" che la dashboard mostra già.

### Il prato: una prova per buca (il primo giorno)

| Buca | Green a | Prova | Potere |
|---|---|---|---|
| 1 · Principiante | 0 | chiudi il primo giro da 18 buche | **Fairway**, stile del widget |
| 2 · Caddie | 4.000 | 5 gemme di fila | **Il consiglio del caddie** |
| 3 · Dilettante | 10.000 | vinci una sfida del giro | **Mulligan** |

### Il laghetto: due prove per buca (qualche giorno)

| Buca | Green a | Prove | Potere |
|---|---|---|---|
| 4 · Handicap 18 | 20.000 | 10 gemme di fila · un giro con 3 bogey o meno | **Mazza forte**, nel minigolf |
| 5 · Handicap 9 | 40.000 | 3 giorni di fila al 70% · un giro senza bogey sui quick | **Golf di notte**, stile del widget |
| 6 · Scratch | 75.000 | 15 gemme di fila · un giro senza disastri | **Buca doppia** |

### La collina: tre prove per buca (settimane, e un'abitudine nuova)

| Buca | Green a | Prove | Potere |
|---|---|---|---|
| 7 · Pro | 125.000 | 20 gemme di fila · 5 giorni di fila al 70% · un giro con 1 bogey o meno | **Trofeo**, stile del widget |
| 8 · Campione | 200.000 | 10 gemme di fila sui medium · un giro a −15 o meglio · 2 giri di fila senza disastri | **Eagle** |
| 9 · Leggenda del green | 300.000 | 25 gemme di fila · un giro senza bogey · 20 giorni al 70% in un mese | **Giacca verde** e **Stagione 2** |

Le soglie dei punti sono quelle dei livelli di oggi **[c'è già]**. Prove e poteri sono **[nuovo]**.

## I poteri del campo

| Potere | Tipo | Cosa fa | Cosa tocca nel codice |
|---|---|---|---|
| Fairway | widget **[cambia]** | Il widget dell'iPhone in verde prato. Oggi si vince a 10.000 punti. | `WidgetTheme.isUnlocked` (Gems.swift); lo stile scelto va in `/status` (PhoneServer.swift) e lo legge `TaskETA.js` |
| Il consiglio del caddie | aiuto **[nuovo]** | A ogni nuovo giro, una riga nel pannello e nel widget: «se servono più di 3 strumenti, chiedi medium». Il testo esiste già nella dashboard ("Cosa ti dicono adesso") e nell'analisi del lunedì: cambia dove si vede. | `GemsGuide.reading` (Gems.swift) riusato; un campo in `PhoneGame`; una riga nel pannello (Views.swift) |
| Mulligan | stime **[nuovo]** | Una volta al giorno il primo bogey non rompe la serie. Si usa da solo, e solo se la serie è almeno di 3. Il sasso resta un sasso (0 punti). | il ciclo della serie in `GemStats.init` (Gems.swift) |
| Mazza forte | minigolf **[nuovo]** | Tiri più lunghi: la pallina parte più forte e fa più sponde, che valgono 50 punti l'una. Vale su tutti i campi del minigolf. | `Golf.pullPower` 7 → 9, `Golf.maxSpeed` 1500 → 2100; i colori della linea di tiro si misurano sul nuovo massimo (`power` in `draw`) |
| Golf di notte | widget **[cambia]** | Il widget notturno, con le gemme che brillano. Oggi si vince con 10 gemme di fila. | come Fairway |
| Buca doppia | stime **[nuovo]** | In ogni giro una buca vale doppio. Si sa dall'inizio del giro quale («la 7 vale doppio»), uguale su Mac, iPhone e Touch Bar. | i punti in `GemStats.init`; il numero della buca ricavato da giorno e giro, niente di salvato |
| Trofeo | widget **[cambia]** | Il widget oro. Oggi si vince a 40.000 punti. | come Fairway |
| Eagle | stime **[nuovo]** | Un diamante su un task medium o long vale 500 punti invece di 300. È raro: 5 su 149 buche finora. | `Gem` e i punti in `GemStats.init`; serve `kind_declared` in `PastTask` |
| Giacca verde | aspetto **[nuovo]** | Tutta l'app in verde e oro, e la bacheca della stagione nella dashboard. Apre la Stagione 2. | solo colori (`Pace`, `Gem.tones`) e la dashboard |

**Gli stili non si scrivono più nel Parameter.** Nella dashboard si sceglie lo stile con un clic e l'app lo manda al widget insieme ai dati di `/status`. Il Parameter resta solo per chi vuole due widget con stili diversi. È la risposta al riquadro "Stili del widget iPhone" che oggi non si capisce: un potere vinto funziona da solo, uno da vincere dice quale buca lo dà.

## Il minigolf: mazza, ghiaccio e biliardo [nuovo]

Il minigolf segreto diventa il premio delle stime: più buche fai con le stime, più campi si aprono nel minigolf, per sempre.

**Buche fatte** vuol dire tutti i task con la stima, anche i bogey: oggi 149. Non si spende niente e non si salva niente: il numero viene dall'indice di task-eta, come le gemme.

| Campo | Si apre | Cosa cambia | Cosa tocca in Golf.swift |
|---|---|---|---|
| Prato **[c'è già]** | subito | il minigolf di oggi | `pullPower` 7, `maxSpeed` 1500, `friction` 0,55, `restitution` 0,8, stop sotto 12 pt/s, `holeRadius` 14, una buca dove c'era il pallino |
| Campo ghiacciato | 200 buche fatte | la pallina scivola: rallenta pochissimo, rimbalza di più, si ferma tardi. Se passa sulla buca troppo veloce ci salta sopra | `friction` 0,55 → 0,85; `restitution` 0,8 → 0,9; stop 12 → 5 pt/s; nuovo `captureSpeed` 900 (sopra, niente buca); colore della pallina e del fondo |
| Biliardo | 888 buche fatte | sei buche, ai quattro angoli e a metà dei lati lunghi; conta solo di sponda | `restitution` 0,8 → 0,92; `friction` 0,55 → 0,6; `holeRadius` 14 → 11 con 6 buche invece di una; nuovo `cushionsNeeded` 1; colore panno |

La **mazza forte** (buca 4 del campo) si somma a qualsiasi campo. Se "10 buche di fila senza sbagliarne una" vuol dire 10 buche di fila al minigolf invece che 10 gemme di fila, cambia una riga sola.

Il campo si sceglie prima del primo tiro con un clic sul nome del campo, nel riquadro in fondo alla lista che già mostra record, serie e sfida.

**Leggero, sempre** (l'app gira sempre in background):
- Ogni potere è un numero, letto quando parte una partita o quando apri la dashboard: nessun timer, nessuna animazione in più a riposo, nessuna immagine o suono nuovo.
- Il timer a 60 al secondo del minigolf gira solo mentre la pallina si muove, come oggi. Sul ghiaccio la pallina corre più a lungo, quindi il timer resta acceso qualche secondo in più, e basta.
- Il biliardo fa 6 controlli di distanza a passo invece di 1: niente di misurabile.
- Le costanti di `Golf` (oggi `static let`) diventano un piccolo insieme di regole, `GolfRules`, scelto all'inizio della partita e passato a `Golf.advance`.
- Buche fatte e mazza forte vengono dall'indice di task-eta: si leggono con la cache che la Touch Bar usa già (`gemStats()`, ricaricata solo quando l'indice cambia), da spostare in un posto comune.

## La sfida del giro [cambia]

Oggi c'è una sfida al giorno («500 punti», «centra 2 stime»), pensata per poche buche: con 50 buche al giorno la vinci a metà mattina. Diventa **una sfida per ogni giro da 18**, presa a caso da questa lista: 5 diamanti, 8 gemme di fila, 3 bogey o meno, nessun disastro, un birdie su un medium, −6 nel giro. Vale 500 punti. Sono 3–5 sfide al giorno, ognuna con un esito chiaro alla fine del giro.

## Equilibrio con circa 50 buche al giorno

I numeri veri, dal 23 al 24 ottobre (le stime partono il 23):
- 149 buche, 55 il primo giorno e 94 il secondo;
- 26.375 punti, in media circa 180 punti a buca, quindi circa 9.000 punti con 50 buche;
- 74% di gemme: 34 diamanti, 19 zaffiri, 58 smeraldi, 38 sassi;
- 4–5 bogey in un giro (il migliore: 2), giro contro il par di solito tra −2 e −13;
- in ogni giro completo c'è almeno un disastro (il migliore: 5,4 volte la stima);
- serie migliore 14; sui medium 5;
- i quick finiscono in bogey 27 volte su 100, i medium 32, i long 14.

Cosa ne segue:
- **I punti aprono i green in fretta**: 40.000 in 4 giorni, 75.000 in una settimana, 300.000 in circa 5 settimane. Dopo la buca 5 a fermarti sono le prove, non i punti, ed è voluto.
- **Le prove salgono di un gradino per zona.** Il prato si chiude il primo giorno. Il laghetto chiede una giornata buona o qualche giorno di fila. La collina chiede un'abitudine nuova, come spezzare i task o dichiarare medium quando servono più di 3 strumenti. Con il 74% di gemme di oggi, 20 di fila arrivano in qualche settimana; 25 di fila e un giro senza bogey chiedono di salire verso l'85%. Per questo si chiama Leggenda.
- **I poteri delle stime restano piccoli.** Buca doppia vale circa il 4% dei punti di una giornata, Eagle il 3–4%, Mulligan fino al 10% (salva una serie). Tutti insieme meno del 20%: il gioco cambia, la classifica no.
- **I campi del minigolf**: con 50 buche al giorno il ghiaccio arriva il quarto giorno e il biliardo dopo circa 18 giorni. Tu sei a 149: il ghiaccio è a 51 buche, circa un giorno.
- **Niente punti dal nulla.** Contano solo i task con la stima, come oggi. Fare tanti task piccoli dà punti, ma non chiude le prove: sono quote, serie e giri, non quantità.
- **Durata**: un campo è una stagione, circa tre mesi se le stime migliorano.

## Dove si vede

**Dashboard** **[cambia]**
- Il riquadro "Stili del widget iPhone" diventa **"Il campo"**: una striscia con le 9 bandierine (chiuse, quella di adesso, quelle da fare).
- Sotto, la buca di adesso: la barra dei punti verso il green e le prove con il loro avanzamento («2 di 3 giorni»).
- Il prossimo potere, con una riga su cosa fa.
- I poteri vinti: gli stili si scelgono con un clic; quelli di gioco dicono cosa hanno fatto oggi («Mulligan usato alle 11:20, serie salvata a 7»).
- Nella parte del minigolf: le buche fatte e quante ne mancano al prossimo campo.
- «Apri la mappa» apre il campo intero, come nella mappa di questa proposta.

**Minigolf** **[cambia]**: nel riquadro in fondo alla lista, durante la partita, il campo su cui giochi («Ghiaccio»); un clic sul nome lo cambia prima del primo tiro.

**Widget iPhone** **[cambia]**
- Piccolo: «Buca 5» e il cerchio della prova più vicina.
- Medio e grande: il giro di gemme (c'è già), la buca di adesso con la prova più vicina, il consiglio del caddie e il ×2 sulla casella della buca doppia.
- Blocco schermo: resta com'è, il tempo prima di tutto.
- Lo stile arriva dalla scelta fatta nella dashboard.

**Touch Bar** **[cambia, sobria]**
- Solo testo, niente gemme né diamanti.
- Il pulsante della Control Strip resta com'è. Quando chiudi una buca del campo, per 6 secondi «Buca 5 chiusa». Quando il Mulligan salva la serie, «Mulligan».
- Nella Touch Bar aperta il giro diventa «Giro 6 · 8/18 · −3 · la 12 vale doppio».

**Avvisi** **[nuovo]**: uno quando chiudi una buca («Buca 5 chiusa: nuovo potere, Golf di notte») e uno quando si apre un campo del minigolf («Campo ghiacciato aperto»). Un clic apre la dashboard.

## Come può crescere

- **Poteri nuovi**: ognuno è un interruttore a sé, legato a una buca. Se ne aggiungono senza toccare il resto. Un'idea già pronta: Vento a favore, il bonus della serie fino a +500.
- **Campi nuovi del minigolf**: un'altra soglia di buche fatte e un'altra serie di numeri in `GolfRules` (per esempio la sabbia, che frena tantissimo). Il biliardo può avere poi una palla da colpire, se lo vorrai.
- **Prove nuove**: ogni prova è una regola che legge le buche (serie, quota, giro, giorni). Se ne aggiungono quando servono, per esempio sui job in background.
- **Stagione 2**: un campo nuovo con 9 buche più difficili e poteri nuovi. I punti ripartono, i poteri vinti restano.

## Primi passi per costruirlo

1. Leggere `kind_declared` dall'indice in `PastTask` (oggi non c'è) e aggiungere a `GemStats` quello che serve alle prove: bogey e disastri per giro, giro contro il par, serie per tipo, giorni al 70%.
2. `Course.swift`: le 9 buche come dati (titolo, zona, soglia, prove, potere) e lo stato del campo calcolato in un solo passaggio sull'indice, come fa `GemStats`. I poteri valgono dal momento in cui li vinci, non all'indietro. Niente di salvato, tranne lo stile scelto.
3. `TaskETA --course-report`: stampa dove sei e le prove con l'avanzamento, e un selftest per ogni tipo di prova. Con l'indice di oggi deve dire: buche 1–4 chiuse, buca 5 in corso.
4. Dashboard: "Il campo" al posto di "Stili del widget iPhone", con la scelta dello stile mandata a `/status`.
5. Minigolf: `GolfRules` al posto delle costanti di `Golf`, con prato e mazza forte. Poi ghiaccio e biliardo, aperti dalle buche fatte, ognuno con un selftest della fisica.
6. I poteri delle stime, uno alla volta e ognuno con il suo test: Mulligan, Buca doppia, Eagle.
7. La sfida del giro al posto della sfida del giorno.
8. Widget e Touch Bar, poi il consiglio del caddie, infine Giacca verde e Stagione 2.

## Dove sei adesso (24 ottobre, ore 16)

- **Buche chiuse: 1, 2, 3, 4.** Titolo: Handicap 18, come oggi nell'app.
- Poteri che avresti: Fairway, il consiglio del caddie, Mulligan, Mazza forte.
- Buche fatte: 149. Il ghiaccio del minigolf a 200 (ne mancano 51, circa un giorno), il biliardo a 888.
- **Buca 5 · Handicap 9**:
  - punti: 26.375 su 40.000, ne mancano 13.625 (circa un giorno e mezzo);
  - 3 giorni di fila al 70%: 2 di 3 (23 ottobre 73%, oggi 76%);
  - un giro senza bogey sui quick: non ancora (il migliore ne ha 1).
- Già vicino alla 6: 15 di fila (il tuo record è 14) e un giro senza disastri (il migliore ne ha uno solo, da 5,4 volte).
