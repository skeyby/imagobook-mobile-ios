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

- **Home:** nel primo prototipo è una striscia verticale continua di sole fotografie e caroselli, senza scritte sopra o sotto. Autore, contesto, didascalia e conversazione appartengono al futuro dettaglio. Conservare posizione del feed e pagina del carosello tornando dal dettaglio.
- **Dettaglio foto/post:** immagine o carosello, didascalia completa e conversazione. Caricare i commenti quando si entra nel dettaglio, mantenendo il post come unità delle interazioni anche se contiene più foto.
- **Profilo:** proposta di testata essenziale e griglia dei post con immagini, filtrati localmente. Aprire un elemento porta al post completo e ai suoi commenti, mantenendo il punto di partenza. Stabilire come rappresentare i rilanci.
- **Creazione:** selezione di una o più immagini, riordino, descrizioni alternative, didascalia e visibilità. Il numero massimo segue l'istanza. Ritaglio, filtri e altri strumenti di editing non sono ancora decisi.
- **Scoperta:** ricerca persone e navigazione per hashtag come base possibile. Un'eventuale griglia Mondo deve spiegare quale insieme di contenuti rappresenta.
- **Attività e salvati:** notifiche e collezioni sono candidati supportati dalle API; decidere la priorità rispetto al primo percorso completo.
- **iPad e Mac:** stessa identità visiva e stessi contenuti, con layout adattato allo spazio, navigazione nativa e azioni utilizzabili da tastiera e puntatore.

La navigazione parte dal canovaccio di OpenBook Mobile. La disposizione dei comandi e l'eventuale uso di tab o sidebar restano da progettare per ciascun formato di schermo.

## Decisioni da discutere

1. **Rilanci:** compaiono nella Home? La griglia profilo rappresenta solo fotografie dell'autore o anche fotografie rilanciate? L'autore originale deve restare riconoscibile.
2. **Media diversi dalle foto:** come rappresentare gli allegati non fotografici dei post misti? Come aprire un post senza immagini raggiunto da notifiche o commenti? Queste destinazioni sono distinte dai feed filtrati. Separare le scelte di lettura dalla possibilità di creare video/audio nella prima versione.
3. **Rapporti e ritaglio:** griglia quadrata o rettangolare? Nel feed rapporto originale o altezza limitata? L'apertura deve comunque permettere di vedere l'immagine completa. Nessuna trasformazione distruttiva implicita sugli originali.
4. **Accesso alle istanze:** scelta libera dell'istanza come nella gemella, oppure un'istanza proposta inizialmente con possibilità di cambiarla? Il modello multi-account non è ancora deciso.
5. **Perimetro iniziale:** quali interazioni servono al primo rilascio? Like/commenti/follow sono una proposta di base; salvati, notifiche, rilanci e geotag possono essere ordinati per priorità. Definire anche quali azioni e contatori compaiono nel feed e quali solo nel dettaglio.
6. **Identità visiva:** marchio, icona, colori e tono dell'interfaccia. Italiano come lingua iniziale, seguendo la gemella; localizzazioni ulteriori da valutare.

## Sequenza proposta per il lavoro

1. Completare le decisioni aperte, concordare il perimetro iniziale e pochi flussi/schizzi per i tre formati di schermo, mantenendo il filtro client-side già deciso.
2. Preparare progetto, identità dell'app, controllo del contratto e nucleo di autenticazione; verificare accesso e sessione.
3. Realizzare un percorso di lettura completo: Home → carosello/dettaglio → profilo, con paginazione, content warning e accessibilità.
4. Aggiungere pubblicazione fotografica e interazioni secondo le priorità concordate; verificare errori e conservazione della bozza.
5. Collaudare su simulatori, Mac e istanza reale, distinguendo compilazione, test automatici e verifica del comportamento effettivo.

Le fasi successive al primo prototipo richiederanno uno scope concreto prima di essere implementate. Le idee più ampie di questo documento non ampliano il perimetro del giro attuale.
