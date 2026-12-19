# ImagoBook · Quaderno del marchio

**Studio 09 · Il marchio e la «a».** [Apri la tavola chiara e scura](index.html).

![Il fascione 02 Compatto e l’icona in più dimensioni](studi/09-anteprima.png)

## Il fascione approvato

ImagoBook usa **02 · Compatto** dello [studio 08](book.html). La scritta «Imago» e il cuore a pennarello con punta intermedia seguono i profili dei disegni originali. Il cuore resta rosso caldo (`#E83838`) in entrambi i temi. Le quattro lettere di «book» sono ridisegnate come tracciati nelle proporzioni del grassetto scelto, così la spaziatura resta stabile senza dipendere dai font installati.

Il [catalogo di Xcode](../../App/Assets.xcassets) comprende due immagini vettoriali su fondo trasparente, con una variante chiara e una scura selezionate dal sistema. Entrambe hanno dimensioni nominali di 328 × 140 punti. La tavola carica gli stessi SVG del catalogo. Il margine trasparente laterale è più stretto rispetto alla tavola di lavoro dello studio 08.

| Risorsa SwiftUI | Contenuto | SVG su chiaro | SVG su scuro |
| --- | --- | --- | --- |
| `Image(.imagoBookLogo)` | Fascione completo | [Nero](../../App/Assets.xcassets/ImagoBookLogo.imageset/ImagoBookLogo.svg) | [Bianco](../../App/Assets.xcassets/ImagoBookLogo.imageset/ImagoBookLogo-dark.svg) |
| `Image(.imagoSignature)` | Firma breve, senza «book» | [Nero](../../App/Assets.xcassets/ImagoSignature.imageset/ImagoSignature.svg) | [Bianco](../../App/Assets.xcassets/ImagoSignature.imageset/ImagoSignature-dark.svg) |

Il fascione completo è centrato nella schermata di accesso. La firma breve compare nella barra a scomparsa della Home.

## L’icona approvata

La [«a» su bianco](studi/09-icona.svg) e la [«a» su antracite](studi/09-icona-dark.svg) riprendono la lettera e il cuore del fascione con le stesse proporzioni. La tavola mostra i disegni quadrati da 1024 × 1024 con una maschera indicativa. Nell’app, [Icon Composer](../../App/AppIcon.icon) separa l’inchiostro e il riempimento del cuore su due livelli vettoriali. Xcode adatta la maschera e le dimensioni a ciascuna piattaforma.

La «a» porta con sé il segno più riconoscibile della firma. A 60 e 40 px si distinguono bene sia il cuore sia l’apertura della lettera. A 20 px il rosso si riduce a un punto. Nella griglia delle app sul simulatore iPhone, la scritta «ImagoBook» sotto l’icona chiarisce il nome anche se la «a» da sola può suggerire un’iniziale diversa.

## Archivio · Studio 08, il peso di «book»

[Confronta le quattro versioni](book.html) oppure [guarda la 02 da sola](book.html#sguardo).

## Come far leggere «book» per secondo

**Punto fermo.** Conserviamo la firma [01 · Inchiostro](studi/01-inchiostro.png) e il cuore sopra la «a» dello [studio 07](cuore.html), con dimensione media, punta intermedia e interno rosso caldo (`#E83838`). La prova riguarda solo «book».

**Perché sembra staccato.** Nella versione attuale «book» è piccolo, ha aste sottili e molto spazio fra le lettere. Sotto una «o» inclinata e piena, quei quattro caratteri così distanziati sembrano una didascalia. La posizione in basso e il corpo piccolo bastano già a suggerire che «Imago» viene prima. Terrei le minuscole dritte del sans serif per distinguere il richiamo a OpenBook dalla firma a mano.

| Versione | Che cosa cambia | Cosa vedo nel fascione |
| --- | --- | --- |
| 00 · Attuale | Peso 400, spaziatura 0,085 em. | Le due «o» sembrano separate e la scritta perde presenza in piccolo. |
| 01 · Più peso | Stesso carattere, corpo, posizione e spaziatura. Il peso passa a 700. | Le aste reggono meglio il confronto con la «g». La parola si allarga e continua a sembrare una riga a sé. |
| 02 · Compatto | Peso 700, spaziatura 0,005 em. La parola sale leggermente e si sposta verso la «g». | Il bordo sinistro della «b» segue l'inizio della «o» grande. L'insieme occupa quasi la stessa larghezza dello 00 con più inchiostro. |
| 03 · Rotondo | Quattro lettere disegnate per la prova, con due cerchi uguali e terminali arrotondati. | La forma riprende il pennarello. La coppia di cerchi si nota di più e dà a «book» una personalità propria. |

**Esito.** Scelta la **02**. Si legge prima «Imago» e poi «book», ancora riconoscibile come firma secondaria. Sulla riduzione in bianco su fondo scuro lo spazio fra le due «o» della 02 diventa molto stretto.

Nella tavola, «Dettaglio» ingrandisce la zona fra la coda della «g» e la «o». «In piccolo» riduce tutte le versioni alla stessa scala. Seleziona un fascione e usa «Mostra solo il marchio» per giudicare l'ordine di lettura. Sono prove nel browser, con il sans disponibile sul sistema per 00–02 e un disegno vettoriale per 03. Il titolo della Home rimane invariato.

## Archivio · Studio 07, il cuore sulla «a»

[Confronta i due fascioni](cuore.html) oppure [guarda il cuore rosso sul marchio isolato](cuore.html#sguardo).

**Scelta del segno.** Resta il cuore a pennarello sopra la «a» di [01 · Inchiostro](studi/01-inchiostro.png). La forma e la posizione del cuore sono identiche nei due fascioni. Cambia solo l'interno, trasparente oppure rosso caldo (`#E83838`). Il tratto segue il colore della firma anche sul fondo scuro. «book» resta invariato.

**Prima impressione.** Con il cuore vuoto leggo una firma. Con il rosso sembra che qualcuno abbia aggiunto una piccola dedica. Nel fascione terrei il rosso con dimensione media e punta intermedia. Con la punta grossa l'interno si stringe fino a sembrare una spunta. Nella testata simulata rimangono pochi pixel di colore e il richiamo al Mi piace è più evidente.

**Esito.** Scelto il cuore rosso con punta intermedia. La resa in Home resta da valutare separatamente.

## Archivio · Studio 06, da Scatto a una zampetta

Zampa e Tre tocchi riprendevano il ventaglio di Scatto con tre polpastrelli. In Tre tocchi la curva della «a» prendeva il posto del cuscinetto. La zampetta poteva far pensare a un'app per animali e in piccolo il cuscinetto si distingueva appena. Di questa prova resta la punta intermedia, vicina alla grossa. I [disegni](PROMPT.md) delle tre punte sono distinti, quindi i profili variano leggermente.

## Archivio · Studio 05, un accento sopra la «a»

Conserviamo il tratto pieno e la «I» ravvicinata di [01 · Inchiostro](studi/01-inchiostro.png). Il bordo ha tolto nitidezza alla scritta ed è stato scartato insieme all'alone. Il nuovo esperimento lascia il colore dell'inchiostro uniforme e aggiunge un piccolo gesto sopra la «a». La posizione, il peso e la dimensione di «book» rimangono invariati. Il suo equilibrio con la «g» è ancora da rivedere.

| Segno | Prima impressione | Limite |
| --- | --- | --- |
| Cuore | Sembra una dedica scritta a mano. La punta segue l'inclinazione della «a». | In piccolo rischia di ricordare il comando Mi piace. |
| Scatto | Tre tratti che possono suggerire il clic di una macchina fotografica o un'esclamazione. | Troppo grandi, i raggi prendono il sopravvento sulla lettera. |
| Scintilla | Un punto di luce. | La stella a quattro punte può ricordare gli strumenti di ritocco automatico. |
| Lampadina | Comunica l'idea di avere un'intuizione. | Nella testata il piccolo attacco si confonde con il bulbo. |
| Volo | Due archi riprendono la «m» e suggeriscono un gabbiano. | È il segno più vicino a un vero accento, ma si può leggere come una tilde. |

**Prima selezione.** Il confronto iniziale era fra Cuore medio e Scatto piccolo con la punta grossa. Il primo è più affettuoso, il secondo è più vicino al mondo della fotografia. Per provare la riduzione confrontare «Con accento» con «Solo firma» sopra le tre foto. La scelta per la Home resta aperta.

## Archivio · Studio 04, un filo di colore

[Tavola dei bordi](bordo.html). Le considerazioni che seguono documentano la prova precedente.

La preferenza è tornata a [01 · Inchiostro](studi/01-inchiostro.png). Il tratto più pieno e il piede della «I» vicino alla «m» danno continuità al nome. L'alone distrae e rende il risultato un po' giocattoloso. In questa prova la forma della scritta resta identica allo 01. Il bordo segue il profilo esterno e gli spazi interni di «Imago». «book» resta monocromatico.

| Prova | Colori | Impressione sul fascione chiaro |
| --- | --- | --- |
| Patina | Petrolio, grigio caldo, rame | Il passaggio dal freddo al caldo si scopre guardando da vicino. |
| Terra | Mattone, terracotta, ocra | Più calda e visibile vicino alla «o». |
| Ardesia | Blu ardesia, grigio azzurro, salvia | La più vicina all'inchiostro monocromatico. |

La prova partiva da **Patina a 1 px**. Il browser disegna il contorno sotto il PNG originale con uno spessore nominale di 0,5, 1 o 1,5 pixel CSS. Lo spessore apparente dipende dalla densità dello schermo e dall'antialiasing. La firma piccola nella simulazione Home parte senza bordo perché lo stesso pixel occupa una quota molto maggiore del tratto.

## Archivio · Grafie e aloni

La [tavola precedente](luce.html) conserva **03 B al 55%** e permette di ritrovare **02 B al 65%**. Le osservazioni seguenti documentano il percorso precedente allo studio 04.

## Autorevisione · Che cosa mi aspetto di trovare?

Queste sono impressioni di chi ha lavorato al marchio e conosce già il nome. Nessun lettore esterno ha partecipato alla prova.

**Se lo vedessi per la prima volta**, penserei a una scritta sul retro di una stampa. Mi aspetterei di sfogliare foto di viaggi, amici e momenti ordinari. Mi sentirei a mio agio anche con una foto un po' mossa, se ritrae un bel momento. È il lato della firma che difenderei.

**Dove potrei fraintendere.** «book» sotto la «o» mi suggerisce un album da comporre, forse persino da ordinare su carta. Il richiamo a OpenBook richiede di conoscere già il progetto. La presenza di altre persone emerge molto meglio dalle fotografie e dai nomi degli autori. Lascerei a questi elementi il compito di raccontare la dimensione sociale. Nella schermata di benvenuto proverei in futuro una sola riga accanto al marchio, «Scopri le foto delle persone che segui», fuori dal disegno.

**Cosa mi rimane.** Ricordo il salto della «m» e la «g» che torna indietro. A colpo d'occhio la prima lettera dello 02 può essere una «l». Lo 03 rende più chiaro l'inizio della parola, anche se la «I» è più sottile e rigida delle altre lettere. Nel prossimo giro confronterei due pesi della stessa asta prima di cambiare di nuovo il resto.

### Cosa ha cambiato il confronto

- **A parità di minuscole.** Nella tavola lo 03 prende solo la «I» da [03 · Attacco](studi/03-attacco.png) e «mago» da [02 · Gesto](studi/02-gesto.png). Il taglio al 19% della larghezza cade nel vuoto in entrambi i PNG. Lo 03 aperto da solo è lo schizzo generato, con minuscole leggermente diverse.
- **A parità di luce.** B e D hanno la stessa forma. Il turchese di D mi ricorda un servizio digitale, l'ambra di B mi fa pensare a una sera d'estate. Il senso di diario rimane in entrambi. Nel fascione terrei B al 55% su carta chiara. Sullo scuro il riflesso si nota di più e merita una regolazione a parte.
- **Con le fotografie.** Il rosso del maglione assorbe bene la luce calda, mentre sulla baia l'arancio sembra un secondo soggetto accanto alla barca. Il ciclista è la prova decisiva. Su una scena tutta in bianco e nero l'unica luce colorata sembra un segnale dell'interfaccia. La firma monocromatica conserva la personalità e lascia che sia la diagonale di sole ad attirarmi. Il titolo di sistema è il confronto più discreto.

**Proposta da discutere.** Fascione completo 03 B, firma senza alone né «book» per la Home. Il confronto nella tavola è una simulazione su fondi uniformi con [immagini di esempio generate](studi/contesto.png). L'app conserva il titolo di sistema.

### Una prova senza suggerire la risposta

Mostrare a una persona che non conosce il nome [il solo fascione](luce.html#sguardo), quindi nasconderlo. Le domande appaiono solo dopo. Annotare la parola letta, cosa si aspetta di fare e il dettaglio che ricorda. Evitare di anticipare «firma», «album» o «social». Per confrontare 02 e 03 usare persone diverse al primo sguardo, perché alla seconda esposizione il nome è già noto. La pagina non acquisisce risposte.

## Appunti del primo giro

## Direzione concordata

ImagoBook è un posto dove guardare le fotografie di altre persone. Immaginiamo una firma a pennarello sul margine di una stampa. La mano suggerisce chi ha scattato, il colore ricorda la luce dello scatto. La foto deve continuare ad attirare lo sguardo per prima.

- **Imago** è la parola da ricordare. Una grafia giocosa, immediata, con le due gobbe diseguali della «m», la «o» inclinata e la «g» che torna verso sinistra. Il riferimento mostrato era *Someone Lovely*. Qui sperimentiamo disegni di lettere senza incorporare il font.
- **book** richiama OpenBook. Nel fascione si legge in basso a destra, sotto la «o», in minuscolo sans serif di peso regolare. La posizione e la scala bastano a dargli meno importanza. Il grigio sul viola e il tratto sottilissimo hanno già dato problemi.
- **Luce** morbida e semitrasparente dietro l'inchiostro nero. Il colore deve poter sparire lasciando un nome riconoscibile. Per il fondo scuro studiare separatamente il segno bianco.
- Prima il fascione orizzontale. La riduzione serve a scoprire difetti del disegno. La scelta dell'icona e qualsiasi modifica all'app vengono dopo.

## Da dove ripartire

![Terza variante di Imago con book sotto la o e luce turchese, blu e rosa](studi/00-riferimento.png)

[00 · Riferimento originale](studi/00-riferimento.png) è la terza variante preferita, ancora in discussione. Conservare il PNG originale per confrontare i passaggi successivi. Nelle prime prove il contorno multicolore dava troppo peso al bordo, il carattere gonfio ricordava gli anni 2010 e il sans lineare perdeva il lato divertente. Il corsivo editoriale portava verso una rivista. La grafia a mano ha riportato il progetto verso una firma personale.

## Primo passaggio · Leggere Imago

Nella [tavola](luce.html) porta l'intensità a zero e nascondi «book». Alterna le due grafie, guardando anche le strisce in fondo. Sono due schizzi generati separatamente, con piccole differenze anche nelle minuscole. Le prove di luce riusano esattamente lo stesso disegno selezionato.

| Studio | Cosa terrei | Cosa rivedrei |
| --- | --- | --- |
| [01 · Inchiostro](studi/01-inchiostro.png) | Le due traverse fanno leggere la «I» anche in piccolo. | Il piede arriva quasi a toccare la «m». L'attacco appare più costruito del resto. |
| [02 · Gesto](studi/02-gesto.png) | Le lettere respirano, la «m» ha ritmo e la coda della «g» lascia spazio alla firma. | Riducendo il disegno si perde il piccolo invito in alto. Resta il rischio di leggere una «l» o una parentesi. |

Il primo giro ha suggerito di tenere fisse le minuscole dello 02 e provare una «I» con una traversa superiore più corta e un piede breve, staccato dalla «m». È l'ipotesi alla base dello 03.

## Secondo passaggio · Dare una ragione al colore

Le tre prove iniziali e la nuova D sono sfondi CSS regolabili. «book» rimane testo separato. Il cursore modifica l'intensità relativa di ciascuna composizione, quindi il valore indicato non equivale all'opacità di ogni pixel.

| Prova | Idea fotografica | Criterio di scelta |
| --- | --- | --- |
| A · Camera oscura | Una fotografia sfocata fino a lasciare tre macchie di luce fredda. | È la più vicina allo 00. Se si ricorda soltanto il gradiente, ridurre l'area colorata. |
| B · Pellicola | Una velatura calda entra da un lato, come su una pellicola esposta per errore. | Lasciare la «o» e «book» su carta pulita. Controllare che la macchia non sembri un evidenziatore. |
| C · Firma | Un solo riflesso nel punto in cui la «g» cambia direzione. | Verificare che accompagni il movimento della penna senza sembrare un indicatore di notifica. |

**Prima lettura.** Ripartirei da 02 B al 65% per il fascione. Il colore attraversa la «m» e si esaurisce prima della firma. Userei A per capire se stiamo perdendo troppo della nuvola originale e C per vedere quanto poco colore basta. A parità di scritta proverei anche B con i colori freddi di A, per distinguere l'effetto della forma da quello della palette.

## Terzo passaggio · Dove funziona

Il riferimento misura 2022 × 778 px. L'altezza visibile di «book» è circa 53 px. A 360 pt di larghezza diventano 9,4 pt. Anche riempiendo tutti i 54 pt della [testata Home](../../App/PhotoTimelineView.swift) diventano appena 3,7 pt. Queste misure riguardano il disegno dello 00, non il corpo tipografico delle nuove prove.

- **Fascione.** Provare il nome completo su fondo bianco, carta e antracite. Controllare che la «g» non invada «book» e che il bordo della luce svanisca senza rettangoli visibili.
- **Home.** Confrontare il titolo attuale con il solo «Imago» monocromatico. Lasciare invariati altezza della barra, comportamento durante lo scorrimento e posizione del pulsante account. Anche mantenere il titolo di sistema è una scelta possibile.
- **Contesto.** Prima di adottare una variante, guardarla sopra un ritratto, un paesaggio saturo e uno scatto in bianco e nero. Verificare cosa si nota per primo e se, tornando sulla Home, il marchio distrae. L'icona resta una ricerca separata.

La tavola mostra fondi uniformi e una simulazione del bianco su scuro. Il browser permette di confrontare le proporzioni. Restano da verificare il materiale traslucido reale, Dynamic Type e la resa sui dispositivi.

## Come continuare

Conservare il numero di ciascuna bozza in `studi/`. Per ogni passaggio aggiungere qui la domanda, il confronto a parità di condizioni, l'osservazione e la scelta ancora aperta o confermata. Evitare di cambiare insieme mano, luce e proporzioni di «book». I [prompt degli studi](PROMPT.md) permettono di riprendere l'esplorazione.

### Riferimenti ragionati

- [Instagram · Mackey Saturday](https://mackeysaturday.com/project/instagram) racconta il lavoro sulle lettere per preservare il carattere familiare della scritta. La lezione per Imago è riconoscere quali gesti vale la pena conservare.
- [Flickr](https://blog.flickr.net/en/2024/02/01/flickrs-20th-birthday-celebration-begins-with-a-photo-contest/) ha costruito un concorso attorno ai due colori del marchio. [Picsart](https://picsart.com/blog/new-chapter-for-picsart/) ha ricavato i colori delle cornici dalle immagini. Sono due strade per dare un ruolo preciso al colore.
- [500px](https://iso.500px.com/meet-the-new-500px-a-bold-new-logo-for-an-evolving-community/) spiega come adattare il marchio allo spazio. Le [linee guida Apple](https://developer.apple.com/design/human-interface-guidelines/branding) invitano a lasciare il primo piano ai contenuti.
- [Schroll, Schnurr e Grewal](https://doi.org/10.1093/jcr/ucy014) studiano la presenza umana evocata dalla scrittura manuale. [Bayes Business School](https://www.bayes.citystgeorges.ac.uk/faculties-and-research/research/bayes-knowledge/2014/september/how-consumers-react-to-visual-and-conceptual-complexity-in-branding-over-multiple-viewings) riassume gli effetti della complessità visiva dopo esposizioni ripetute. Sono spunti per le prove, senza conclusioni specifiche sugli utenti di ImagoBook.
