# Kickoff ImagoBook

Documento di lavoro del 15 dicembre 2026. Le proposte generali restano da discutere; il primo prototipo locale ha il perimetro ristretto riportato sotto. Per le capacità implementate e l'avvio vedere il [README](../README.md).

## Decisioni confermate

- ImagoBook è un'app «Instagram-like» che usa il backend REST di OpenBook.
- Le piattaforme sono iPhone, iPad e macOS.
- Foto e caroselli sono al centro della prima versione, insieme a didascalie e interazioni social.
- OpenBook Mobile è la gemella «Facebook-like» e il riferimento tecnico da cui partire per le linee guida.
- Il canovaccio generale di OpenBook Mobile rimane valido: ImagoBook cambia soprattutto la presentazione, rendendola molto più centrata sulle fotografie.
- Feed e griglie fotografiche mostrano i post con almeno un allegato immagine. Il filtraggio avviene nel client dopo la lettura delle normali pagine REST; non richiede modifiche a OpenBook.
- Commenti e conversazione si mostrano entrando nel dettaglio della foto/post, senza occupare il feed con thread o anteprime dei commenti.
- Il primo giro implementativo è autorizzato per un prototipo semplice da eseguire localmente.

## Primo prototipo concordato

- Accesso come nella gemella: scelta dell'istanza, browser di sistema, OAuth/PKCE e sessione nel Portachiavi. ImagoBook mantiene una propria identità OAuth e Keychain.
- Solo timeline personale (`engine=timeline`), senza feed Mondo né selettore del feed.
- Foto a tutta larghezza della lista e con altezza proporzionale all'immagine effettiva, separate da 3 pixel fisici del colore di sfondo dell'app: bianco in tema chiaro e nero in tema scuro. Niente riquadri quadrati imposti, intestazioni autore/rilancio o margini delle schede. Filtro locale e paginazione invariata.
- Finitura come nella gemella: angoli smussati a raggio 4 e bordino interno da un pixel fisico, adattato al tema chiaro/scuro, per distinguere delicatamente le fotografie.
- Per i post con più immagini, carosello orizzontale navigabile anche con pulsanti accessibili.
- Dettaglio al tocco della foto, descrizione, commenti e interazioni sono rinviati al giro successivo; il prototipo non presenta un'azione di dettaglio ancora vuota.
- Nessuna pubblicazione, ricerca, griglia profilo, collezione o notifica in questo giro.

## Estensione concordata: autore e Mi piace

- Overlay in basso a sinistra con foto profilo e nome dell'autore originale, su materiale traslucido leggibile rispetto alla fotografia e al tema.
- Cuore rosso minimale in basso a destra solo quando il post ha già un Mi piace dell'utente corrente.
- Doppio tocco/clic su una fotografia per mettere o togliere Mi piace. Nei post multifoto il like appartiene al post e resta coerente passando da un'immagine all'altra.
- Swipe e frecce mantengono la navigazione del carosello. Stato confermato dal server e nessun reinvio automatico dopo errori o esiti incerti.
- Questa estensione non introduce ancora il dettaglio della foto o altre interazioni social.

## Estensione concordata: profilo minimale

- Tocco/clic su avatar o nome nell'overlay per aprire il profilo dell'autore originale.
- Nome visualizzato come titolo della pagina, al posto di «Profilo», sia per gli altri utenti sia per il proprio account. La testata sotto il titolo contiene foto profilo, nick e subito la biografia, senza ripetere il nome, copertina o campi aggiuntivi.
- Sotto la testata, fotografie srotolate verticalmente come nella Home, senza griglia. Stesso codice per filtro client-side, scroll infinito, caroselli, content warning, overlay e doppio tocco/clic per i Mi piace.
- Stato dei like condiviso tra Home e profili; ritorno indietro conservando la posizione e la foto selezionata del carosello di origine.
- La sorgente REST del profilo comprende i post e i rilanci previsti dal contratto. L'overlay identifica sempre l'autore originale. Per profili remoti la lista è una vista parziale dei contenuti noti all'istanza.
- Dettaglio fotografico, commenti, follow e pubblicazione rimangono fuori da questa estensione.

## Estensione concordata: account nel menu

- In alto a destra, avatar dell'utente autenticato al posto dell'icona generica; l'icona rimane come fallback se la foto non è disponibile.
- Nel menu, prima di Aggiorna, avatar e nome visualizzato selezionabili per aprire il proprio profilo. Il nome utente è solo il fallback se manca un nome visualizzato. Schermata, galleria e interazioni sono le stesse dei profili altrui.
- Il menu è un popover ancorato all'avatar, dimensionato sul contenuto entro la larghezza disponibile. Il nome rimane su una riga; nomi che superano lo spazio dello schermo vengono abbreviati con i puntini.
- L'identità proviene da `/me`; eventuali errori hanno un nuovo tentativo esplicito e non vengono interpretati come un account senza profilo.

## Estensione concordata: Content Warning

I post protetti mostrano la prima anteprima fortemente sfocata, con il testo dell'avviso e l'invito a toccare/cliccare al centro. L'intero riquadro apre le foto. Prima della conferma si carica solo quella prima anteprima, sempre sfocata; carosello, altre immagini e interazioni vengono creati dopo. La stessa presentazione vale in Home e nei profili. Se il post cambia avviso o allegati si torna alla copertura; se anteprima o testo mancano rimane un avviso generico utilizzabile.

## Estensione concordata: testata a scomparsa

- Titolo della Home abbreviato in «Imago».
- Scorrendo verso i contenuti successivi la barra del titolo scorre via; invertendo la direzione riappare, anche prima di tornare in cima.
- Avatar e menu rimangono flottanti in alto a destra, indipendenti dalla barra, e utilizzabili anche nei profili.
- Lo svelamento della barra non cambia dimensioni o posizione del contenitore del feed. I rimbalzi ai bordi e le piccole oscillazioni non devono farla lampeggiare.

## Direzione tecnica iniziale

Le [linee guida](../AGENTS.md) riprendono SwiftUI, Swift 6 e i target minimi iOS 17/macOS 14 dalla gemella. Sono una base iniziale, modificabile se emergeranno esigenze diverse durante la progettazione.

Il prototipo riusa tramite copia selettiva modelli REST, OAuth/PKCE, Keychain, gestione della sessione e test della gemella, adattando il trasporto al solo perimetro necessario. Feed e caroselli sono specifici di ImagoBook. Non ci sono dipendenze di compilazione tra repository né un nuovo modulo condiviso.

L'app avrà una propria identità: bundle identifier, callback OAuth e namespace Keychain distinti. Nessuna modifica al backend o alla gemella è prevista in questa fase.

## Cosa offre il contratto attuale

Fonte verificata: [`openapi.json`](https://github.com/skeyby/openbook/blob/main/docs/api/openapi.json), nel checkout locale `../openbook/docs/api/openapi.json` dalla radice del repository, versione dichiarata `0.1.0-draft`, letta il 15 dicembre 2026. È una lettura del contratto locale, non una verifica su un server attivo.

| Esigenza | Supporto e vincoli nel contratto |
| --- | --- |
| Accesso | OAuth con registrazione di client pubblico e Authorization Code/PKCE; identità corrente tramite `/me`. |
| Home | `/posts?engine=timeline`: feed personale con eventuali rilanci e paginazione del server. Nessun filtro documentato per tipo di allegato. |
| Scoperta | `/posts?engine=world`: post pubblici remoti già nella cache, con le esclusioni del feed Mondo. Non è un catalogo globale delle fotografie. Feed per hashtag disponibile. |
| Profili | Dati profilo, follow, follower/following e post del profilo. La lista dei post include anche rilanci; per i profili remoti è una vista locale parziale. `/me/posts` elenca invece i propri post, senza rilanci. |
| Foto e caroselli | `postAttachments` ordinati, con URL, anteprima, MIME type, dimensioni eventualmente mancanti e testo alternativo. Più allegati restano un singolo post. |
| Pubblicazione | Multipart con foto, didascalia anche vuota in presenza di allegati, ordine, testi alternativi e visibilità. Limiti da `/instance`; località opzionale risolta dal server a una città. |
| Video | Previsti dal backend se abilitati dall'istanza. L'invio è differito: `202` e monitoraggio della pubblicazione, distinti dal successo immediato `201`. Il ruolo dei video nell'app resta da decidere. |
| Interazioni | Like dei post, commenti/risposte, follow e richieste di follow, rilanci, collezioni e notifiche sono documentati. I like dei commenti sono leggibili ma non modificabili via API. |
| Ricerca | Ricerca profili, senza paginazione; il contratto letto non documenta una ricerca generale di foto o didascalie. |
| Funzioni ulteriori | Non sono documentati endpoint per Stories, Reels dedicati, messaggistica privata o modifica del profilo. Non sono promesse per la prima versione. |

## Regole del feed fotografico

- Il client riceve tutti i tipi di post restituiti da ogni pagina REST e seleziona quelli con almeno un allegato immagine, riconosciuto dal MIME type. Avatar, anteprime di video e immagini inserite nel Markdown non rendono un post fotografico.
- Un post con più immagini rimane una sola voce con un carosello. Un post misto con immagini e altri allegati supera il filtro; la presentazione degli allegati non fotografici resta da definire, conservandone i dati.
- La paginazione server resta invariata: per esempio, il server restituisce 20 post e il client ne aggiunge 3 alla lista perché solo questi contengono immagini. La lista è continua, con scroll infinito; avvicinandosi al fondo si carica la pagina server successiva e si applica lo stesso filtro.
- Il cursore e il `Link` di continuazione appartengono alla pagina originale, inclusi i post scartati. Non si ricostruiscono a partire dall'ultima fotografia visibile.
- Se una pagina non contiene immagini ma ha una continuazione, il client passa automaticamente alla successiva. Non sono previsti limiti di pagine da scandire né pulsanti per proseguire manualmente. Restano la gestione ordinaria degli errori e il termine della sorgente indicato dal server.
- Ordinamento, deduplicazione, autore originale, contesto dei rilanci, visibilità e content warning rimangono quelli del post. La selezione locale non deve caricare anteprime protette prima della conferma dell'utente.

## Esperienza confermata e proposte di layout

- **Home:** striscia verticale continua di fotografie e caroselli, senza intestazioni sopra o sotto. Le estensioni confermate aggiungono autore e cuore in overlay. Contesto completo, didascalia e conversazione appartengono al futuro dettaglio. Conservare posizione del feed e pagina del carosello tornando da un profilo o dal futuro dettaglio.
- **Dettaglio foto/post:** immagine o carosello, didascalia completa e conversazione. Caricare i commenti quando si entra nel dettaglio, mantenendo il post come unità delle interazioni anche se contiene più foto.
- **Profilo:** testata e lista verticale fotografica confermate nell’estensione sopra. Una griglia e l’apertura del dettaglio con commenti restano proposte future.
- **Creazione:** selezione di una o più immagini, riordino, descrizioni alternative, didascalia e visibilità. Il numero massimo segue l'istanza. Ritaglio, filtri e altri strumenti di editing non sono ancora decisi.
- **Scoperta:** ricerca persone e navigazione per hashtag come base possibile. Un'eventuale griglia Mondo deve spiegare quale insieme di contenuti rappresenta.
- **Attività e salvati:** notifiche e collezioni sono candidati supportati dalle API; decidere la priorità rispetto al primo percorso completo.
- **iPad e Mac:** stessa identità visiva e stessi contenuti, con layout adattato allo spazio, navigazione nativa e azioni utilizzabili da tastiera e puntatore.

La navigazione parte dal canovaccio di OpenBook Mobile. La disposizione dei comandi e l'eventuale uso di tab o sidebar restano da progettare per ciascun formato di schermo.

## Decisioni da discutere

1. **Rilanci:** Home e lista profilo seguono attualmente le rispettive sorgenti REST, inclusi i rilanci previsti dal contratto, mantenendo riconoscibile l’autore originale. Resta da decidere la presentazione del contesto di rilancio nel futuro dettaglio o in eventuali griglie.
2. **Media diversi dalle foto:** come rappresentare gli allegati non fotografici dei post misti? Come aprire un post senza immagini raggiunto da notifiche o commenti? Queste destinazioni sono distinte dai feed filtrati. Separare le scelte di lettura dalla possibilità di creare video/audio nella prima versione.
3. **Rapporti e ritaglio:** griglia quadrata o rettangolare? Nel feed rapporto originale o altezza limitata? L'apertura deve comunque permettere di vedere l'immagine completa. Nessuna trasformazione distruttiva implicita sugli originali.
4. **Accesso alle istanze:** scelta libera dell'istanza come nella gemella, oppure un'istanza proposta inizialmente con possibilità di cambiarla? Il modello multi-account non è ancora deciso.
5. **Perimetro iniziale:** i Mi piace sono confermati nelle estensioni sopra. Commenti/follow restano da discutere; salvati, notifiche, rilanci e geotag possono essere ordinati per priorità. Definire anche quali altre azioni e contatori compaiono nel feed e quali solo nel dettaglio.
6. **Identità visiva:** marchio, icona, colori e tono dell'interfaccia. Italiano come lingua iniziale, seguendo la gemella; localizzazioni ulteriori da valutare.

## Sequenza proposta per il lavoro

1. Completare le decisioni aperte, concordare il perimetro iniziale e pochi flussi/schizzi per i tre formati di schermo, mantenendo il filtro client-side già deciso.
2. Preparare progetto, identità dell'app, controllo del contratto e nucleo di autenticazione; verificare accesso e sessione.
3. Realizzare un percorso di lettura completo: Home → carosello/dettaglio → profilo, con paginazione, content warning e accessibilità.
4. Aggiungere pubblicazione fotografica e interazioni secondo le priorità concordate; verificare errori e conservazione della bozza.
5. Collaudare su simulatori, Mac e istanza reale, distinguendo compilazione, test automatici e verifica del comportamento effettivo.

Le fasi successive al primo prototipo richiederanno uno scope concreto prima di essere implementate. Le idee più ampie di questo documento non ampliano il perimetro del giro attuale.
