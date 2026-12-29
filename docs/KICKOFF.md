# Kickoff ImagoBook

Documento di lavoro del 15 dicembre 2026. Le proposte generali restano da discutere; il primo prototipo locale ha il perimetro ristretto riportato sotto. Per le capacità implementate e l'avvio vedere il [README](../README.md).

## Decisioni confermate

- Un solo interruttore «Contenuto sensibile» sotto «Posizione attuale» attiva il CW per l’intero post. Il motivo è facoltativo e può contenere fino a 255 caratteri.

- Sui profili altrui il pulsante ••• affianca l’avatar a destra e raccoglie condivisioni e blocco. Il lucchetto rosso a sinistra sostituisce il follow per gli account bloccati e permette lo sblocco. Entrambe le operazioni richiedono conferma. Si può bloccare anche dal menu di post e commenti e gestire gli account bloccati dalle impostazioni.

- Nel dettaglio del post il pulsante ••• sostituisce l’icona di condivisione. Le azioni di condivisione precedono «Segnala post». Il menu ••• sulla destra di un commento permette di segnalare quel commento. Il modulo riprende quello di OpenBook Mobile.

- Fase 4. Dal dettaglio di un post, da un profilo o da un hashtag si può scegliere tra invio a una persona su OpenBook con messaggio facoltativo e condivisione di sistema. Solo nel dettaglio, il menu in alto a destra sul media permette anche il rilancio manuale e il suo annullamento, entrambi con conferma. La creazione di citazioni resta esclusa. Non sono inclusi cronologia, chat e ricezione delle condivisioni tramite notifiche.

- Fase 3. La composizione supporta caroselli misti, selezione ordinata dalla libreria, scatti aggiuntivi, anteprima, riordino e rimozione con conferma. Ogni allegato ha una descrizione alternativa distinta. La percentuale indica i byte inviati. Interrompere il trasferimento non garantisce di annullare la pubblicazione sul server.

- Fase 2. Nel dettaglio, tra didascalia e commenti, compaiono data e ora locali, app di origine e località se disponibili. Una scheda apre il post citato con consenso CW indipendente. La timeline mantiene il layout fotografico. Didascalie, biografie e commenti condividono la lettura del Markdown, senza comandi di formattazione nell’editor.

- Fase 1. Interfaccia e permessi in italiano, inglese e finlandese, lingua scelta dal sistema e inglese di riserva. Le richieste API comunicano la lingua dell’app. I riferimenti agli account eliminati nascondono avatar, handle e collegamenti. Il login mantiene HTTPS implicito e verifica schemi e porte.

- Le foto visibili usano la massima risoluzione disponibile via REST anche in Home, sui profili e negli hashtag. Il pinch ingrandisce temporaneamente la foto fino a 6× senza aprire il dettaglio. Al rilascio si torna alla posizione originale. Il doppio tocco resta dedicato al Mi piace.

- Primo compositore dalla Home con un pulsante centrale in basso delle dimensioni dell’avatar profilo. La fotocamera parte in modalità foto e offre la scelta dalla libreria e la modalità video. La pagina successiva dà priorità al media e permette di aggiungere descrizione, testo alternativo e posizione. Il primo giro con un solo allegato è stato esteso nella fase 3.
- La fotocamera preferisce HEIC. Per gli scatti e le importazioni HEIC/HEIF l’app crea automaticamente una copia AVIF per il post, preservando l’HDR quando possibile e usando JPEG come alternativa. L’originale resta intatto e l’utente riceve un avviso solo in caso di errore.


- Biografie e commenti rendono navigabili gli hashtag e le menzioni complete come nelle didascalie. La pagina hashtag riprende la testata del profilo con un grande # centrale e la condivisione del tag. Il pulsante + segue subito il tag sulla propria istanza. La spunta chiede conferma per smettere di seguirlo. Sulle istanze prive della rotta il pulsante resta disabilitato con una spiegazione, senza bloccare la galleria.

- Nella testata dei profili due comandi circolari affiancano l’avatar. A sinistra si può seguire un profilo o consultare lo stato della richiesta. La spunta permette di smettere di seguire il profilo e l’orologio di ritirare una richiesta in attesa. Entrambe le azioni richiedono conferma. A destra si apre il menu di condivisione. Nel proprio profilo resta solo la condivisione e l’avatar rimane centrato.

- ImagoBook è un'app «Instagram-like» che usa il backend REST di OpenBook.
- Il fascione usa la firma «Imago» a pennarello dello studio 01 · Inchiostro. Sopra la «a» c'è il cuore dello studio 07 con tratto intermedio e riempimento rosso (`#E83838`). Per «book» sotto la «o», richiamo a OpenBook, è approvata la variante 02 · Compatto dello [studio 08](../analysis/logo_design/book.html). Il fascione completo appare nella schermata di accesso e la firma breve nella Home. Il [catalogo](../App/Assets.xcassets) include le due versioni per i temi chiaro e scuro.
- L'[icona dell'app](../App/AppIcon.icon) riprende la sola «a» con il cuore dello [studio 09](../analysis/logo_design/index.html) su iPhone, iPad e Mac.
- Le piattaforme sono iPhone, iPad e macOS.
- Foto e caroselli sono al centro della prima versione, insieme a didascalie e interazioni social.
- OpenBook Mobile è la gemella «Facebook-like» e il riferimento tecnico da cui partire per le linee guida.
- Il canovaccio generale di OpenBook Mobile rimane valido: ImagoBook cambia soprattutto la presentazione, rendendola molto più centrata sulle fotografie.
- Feed e griglie fotografiche mostrano i post con almeno un allegato immagine o video, secondo l'estensione concordata sotto. Il filtraggio avviene nel client dopo la lettura delle normali pagine REST; non richiede modifiche a OpenBook.
- Commenti e conversazione si mostrano entrando nel dettaglio della foto/post, senza occupare il feed con thread o anteprime dei commenti.
- Il primo giro implementativo è autorizzato per un prototipo semplice da eseguire localmente.

## Primo prototipo concordato

- Accesso come nella gemella: scelta dell'istanza, browser di sistema, OAuth/PKCE e sessione nel Portachiavi. ImagoBook mantiene una propria identità OAuth e Keychain.
- Solo timeline personale (`engine=timeline`), senza feed Mondo né selettore del feed.
- Foto a tutta larghezza della lista e con altezza proporzionale all'immagine effettiva, separate da 3 pixel fisici del colore di sfondo dell'app: bianco in tema chiaro e nero in tema scuro. Niente riquadri quadrati imposti, intestazioni autore/rilancio o margini delle schede. Filtro locale e paginazione invariata.
- Finitura come nella gemella: angoli smussati a raggio 4 e bordino interno da un pixel fisico, adattato al tema chiaro/scuro, per distinguere delicatamente le fotografie.
- Per i post con più immagini, carosello orizzontale navigabile anche con pulsanti accessibili.
- In Home, nei profili e negli hashtag, un tocco o clic singolo sulla foto caricata apre lo stesso dettaglio della didascalia, mantenendo la selezione del carosello. Il doppio tocco ha la precedenza per il Mi piace.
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

- Dopo Aggiorna, Impostazioni riprende la pagina di OpenBook Mobile. Scollega istanza è disponibile solo nelle impostazioni e richiede conferma.
- La cancellazione definitiva dell’account OpenBook è separata dalla disconnessione locale. Richiede un codice via email e una conferma finale.
- Privacy e assistenza di ImagoBook sono raggiungibili anche dal login. Prima della release vanno pubblicate le pagine nelle tre lingue su apps.brancatelli.it, sotto `/imagobook/`, `/it/imagobook/` e `/fi/imagobook/`.

- In alto a destra, avatar dell'utente autenticato al posto dell'icona generica; l'icona rimane come fallback se la foto non è disponibile.
- Nel menu, prima di Aggiorna, avatar e nome visualizzato selezionabili per aprire il proprio profilo. Il nome utente è solo il fallback se manca un nome visualizzato. Schermata, galleria e interazioni sono le stesse dei profili altrui.
- Il menu è un popover ancorato all'avatar, dimensionato sul contenuto entro la larghezza disponibile. Il nome rimane su una riga; nomi che superano lo spazio dello schermo vengono abbreviati con i puntini.
- L'identità proviene da `/me`; eventuali errori hanno un nuovo tentativo esplicito e non vengono interpretati come un account senza profilo.

## Estensione concordata: Content Warning

I post protetti mostrano la prima anteprima fortemente sfocata, con il testo dell'avviso e l'invito a toccare/cliccare al centro. L'intero riquadro apre le foto. Prima della conferma si carica solo quella prima anteprima, sempre sfocata; carosello, altre immagini e interazioni vengono creati dopo. La stessa presentazione vale in Home e nei profili. Se il post cambia avviso o allegati si torna alla copertura; se anteprima o testo mancano rimane un avviso generico utilizzabile.

Estensione concordata: un pulsante con occhio barrato permette di richiudere il CW; nei video si trova nei controlli mostrati al tocco. Il post si ricopre anche quando esce interamente dallo schermo, mantenendo lo svelamento durante paging e fullscreen. Richiudere nasconde anche il testo e ferma il video inline. La copertura conserva l'altezza della riga per evitare salti del feed. Anche modificare il testo protetto richiede una nuova conferma.

## Prova autorizzata: anteprima del testo

- Sotto foto e video, testo del post per un massimo di tre righe, con lo stesso corpo piccolo del nome autore.
- Una sola linguetta sotto il carosello, condivisa da Home e profili: leggermente rientrata, collegata alla foto, con bordo sottile aperto sopra e angoli inferiori a raggio 6. Tre righe in corpo piccolo; se il testo manca compare «Apri post».
- Markdown nativo, link con schemi ammessi e nessun caricamento implicito delle immagini nel testo.
- Testo coperto dal CW insieme ai media. Il dettaglio completo è concordato nell’estensione seguente.
- È una prova dell'impaginazione richiesta dall'utente, da valutare visivamente prima di consolidarla come scelta definitiva.

## Estensione concordata: linguetta e dettaglio

- Impaginazione della linguetta approvata dal mockup, con tre righe e 5 pixel fisici di spazio tra righe di post (i precedenti 3 più 2). La successiva correzione visiva aggiunge sei punti sotto la linguetta, elimina la freccia e rende più leggibile il contorno. Lo sfondo dell’app è leggermente grigio nei due temi; la linguetta ha un fondo carta distinto, rientro di 4 punti e angoli inferiori a raggio 6.
- Selezionare il sotto della foto apre il dettaglio del post, anche dai profili: foto/video selezionato, testo completo e thread dei commenti sotto, seguendo il modello della gemella.
- Stessi componenti per media, carosello, CW e Mi piace. Il consenso passa al dettaglio solo se avviso, testo e allegati sono identici alla rappresentazione riletta dal server. I commenti restano coperti e non vengono richiesti prima del consenso.
- Il testo completo nel dettaglio riusa la stessa linguetta del feed, con identico font e dimensione ma senza troncamento né limite di righe.
- Thread in lettura con risposte annidate, paginazione originale, retry e indisponibilità distinti dal vuoto. Il dettaglio consente di pubblicare un commento testuale al post. Il contratto REST esclude gli allegati in creazione.
- Nel dettaglio il CW resta svelato mentre si scorre il thread; il pulsante di richiusura copre anche testo e commenti. Il ritorno conserva il feed e la foto selezionata di origine.

## Estensione concordata: menzioni e hashtag

- Evidenziare account completi (`@nome@dominio`) e hashtag nelle descrizioni, in preview e nel dettaglio, seguendo le regole della gemella senza cambiare il look della linguetta.
- Il tocco sulla menzione apre il profilo minimale tramite una risoluzione esatta nella ricerca dell’istanza. Nomi brevi senza dominio non vengono associati arbitrariamente a un account.
- Il tocco sull’hashtag apre lo stream dei post già noti all’istanza, filtrato localmente per foto/video, con lo stesso scorrimento infinito, carosello, CW e Mi piace della Home. La paginazione del feed hashtag resta distinta da quella della timeline.
- Il testo ordinario della preview continua ad aprire il post. Codice, URL ordinari e alt text delle immagini Markdown non diventano menzioni/hashtag. Nessuna schermata di ricerca generale o importazione remota fa parte di questo giro.

## Ricerca confermata nel menu account

- Cerca profili e hashtag insieme o separatamente con `@` e `#`. Servono due caratteri oltre al prefisso.
- La voce Cerca apre una pagina dedicata. Tutto mostra prima gli hashtag, di norma tre, aggiungendone altri se i profili lasciano spazio. Profili e Hashtag interrogano il server separatamente. Indietro torna ai risultati e poi alla schermata di partenza. Nessuna cronologia persistente.

## Estensione concordata: testata a scomparsa

- Titolo della Home abbreviato in «Imago».
- Scorrendo verso i contenuti successivi la barra del titolo scorre via; invertendo la direzione riappare, anche prima di tornare in cima.
- Avatar e menu rimangono flottanti in alto a destra, indipendenti dalla barra, e utilizzabili anche nei profili.
- Lo svelamento della barra non cambia dimensioni o posizione del contenitore del feed. I rimbalzi ai bordi e le piccole oscillazioni non devono farla lampeggiare.

## Estensione concordata: video

- Home e profili includono anche i post con soli video; i caroselli misti mantengono l'ordine di immagini e video restituito dal server. Audio e altri tipi di allegato restano conservati nel modello, senza una presentazione dedicata.
- Stessa larghezza, posizione, spaziatura, angoli e bordo delle foto. Altezza proporzionale al filmato effettivo, anche senza dimensioni nell'API.
- Come nella gemella, autoplay inizialmente muto quando il video selezionato è sufficientemente visibile. Un solo player condiviso; le pagine nascoste del carosello non riproducono video. Uscendo dalla schermata si rilascia il player; in background si interrompe la riproduzione e si disattiva l'audio.
- Tocco/clic per mostrare i controlli nativi e il comando per attivare/disattivare l'audio. Durante i controlli gli overlay del post e le frecce sono nascosti; il comando × li ripristina. A controlli nascosti rimane il doppio tocco/clic per il Mi piace.
- Il Content Warning impedisce di creare il player: prima della conferma è ammessa solo l'immagine di anteprima del primo allegato, sfocata. Se il suo URL coincide con il filmato si usa la copertura generica.
- Nessuna pubblicazione video, modifica al backend o nuova dipendenza fa parte di questa estensione.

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
| Video | Lettura da `postAttachments`, con URL, MIME type e dimensioni opzionali, usata nell'estensione concordata. Se la pubblicazione video è abilitata dall'istanza, l'invio è differito (`202` e monitoraggio), distinto dal successo immediato `201`. |
| Interazioni | Like dei post, commenti/risposte, follow e richieste di follow, rilanci, collezioni e notifiche sono documentati. I like dei commenti sono leggibili ma non modificabili via API. |
| Ricerca | Ricerca profili e hashtag, senza paginazione; il contratto letto non documenta una ricerca generale di foto o didascalie. |
| Funzioni ulteriori | Non sono documentati endpoint per Stories, Reels dedicati o modifica del profilo. Non sono promesse per la prima versione. |

## Regole del feed fotografico

- Il client riceve tutti i tipi di post restituiti da ogni pagina REST e seleziona quelli con almeno un allegato immagine o video, riconosciuto dal MIME type. Avatar, anteprime e immagini inserite nel Markdown non rendono un post idoneo.
- Un post con più allegati visivi rimane una sola voce con un carosello. Un post misto mostra immagini e video nell'ordine originale; gli altri allegati sono accessibili tramite link nel dettaglio.
- La paginazione server resta invariata: per esempio, il server restituisce 20 post e il client ne aggiunge 3 alla lista perché solo questi contengono immagini o video. La lista è continua, con scroll infinito; avvicinandosi al fondo si carica la pagina server successiva e si applica lo stesso filtro.
- Il cursore e il `Link` di continuazione appartengono alla pagina originale, inclusi i post scartati. Non si ricostruiscono a partire dall'ultima fotografia visibile.
- Se una pagina non contiene immagini o video ma ha una continuazione, il client passa automaticamente alla successiva. Non sono previsti limiti di pagine da scandire né pulsanti per proseguire manualmente. Restano la gestione ordinaria degli errori e il termine della sorgente indicato dal server.
- Ordinamento, deduplicazione, autore originale, contesto dei rilanci, visibilità e content warning rimangono quelli del post. La selezione locale non deve caricare anteprime protette prima della conferma dell'utente.

## Esperienza confermata e proposte di layout

- **Home:** striscia verticale continua di fotografie e caroselli, senza intestazioni sopra o sotto. Le estensioni confermate aggiungono autore e cuore in overlay. La linguetta porta al dettaglio con testo completo e thread; le ulteriori interazioni restano da concordare. Conservare posizione del feed e pagina del carosello tornando da un profilo o dal dettaglio.
- **Dettaglio foto/post:** immagine o carosello, didascalia completa e conversazione. Caricare i commenti quando si entra nel dettaglio, mantenendo il post come unità delle interazioni anche se contiene più foto.
- **Profilo:** testata e lista verticale fotografica confermate nell’estensione sopra. La linguetta apre lo stesso dettaglio della Home; una griglia resta una proposta futura.
- **Creazione:** selezione di una o più immagini, riordino, descrizioni alternative, didascalia e visibilità. Il numero massimo segue l'istanza. Ritaglio, filtri e altri strumenti di editing non sono ancora decisi.
- **Scoperta:** elenco dei tag seguiti, tendenze, ricerca persone e navigazione per hashtag come base possibile. Un'eventuale griglia Mondo deve spiegare quale insieme di contenuti rappresenta.
- **Attività e salvati:** notifiche e collezioni sono candidati supportati dalle API; decidere la priorità rispetto al primo percorso completo.
- **iPad e Mac:** stessa identità visiva e stessi contenuti, con layout adattato allo spazio, navigazione nativa e azioni utilizzabili da tastiera e puntatore.

La navigazione parte dal canovaccio di OpenBook Mobile. La disposizione dei comandi e l'eventuale uso di tab o sidebar restano da progettare per ciascun formato di schermo.

## Decisioni da discutere

1. **Rilanci:** Home e lista profilo seguono attualmente le rispettive sorgenti REST, inclusi i rilanci previsti dal contratto, mantenendo riconoscibile l’autore originale. Resta da decidere la presentazione del contesto di rilancio nel futuro dettaglio o in eventuali griglie.
2. **Altri media e creazione:** la lettura dei video è concordata sopra. Come rappresentare audio e altri allegati? Come aprire post senza media visivi raggiunti da notifiche o commenti? Queste destinazioni sono distinte dai feed filtrati. Restano da decidere la creazione di caroselli e gli allegati audio.
3. **Rapporti e ritaglio:** griglia quadrata o rettangolare? Nel feed è confermato il rapporto originale; un limite di altezza rimane un eventuale cambiamento da discutere. L'apertura deve comunque permettere di vedere l'immagine completa. Nessuna trasformazione distruttiva implicita sugli originali.
4. **Accesso alle istanze:** scelta libera dell'istanza come nella gemella, oppure un'istanza proposta inizialmente con possibilità di cambiarla? Il modello multi-account non è ancora deciso.
5. **Perimetro iniziale:** i Mi piace sono confermati nelle estensioni sopra. Le risposte annidate e la modifica dei commenti restano da discutere. I salvati e le notifiche possono essere ordinati per priorità. Definire anche quali altre azioni e contatori compaiono nel feed e quali solo nel dettaglio.
6. **Interfaccia e localizzazioni.** Restano da definire i colori e il tono dell'interfaccia. L'italiano è la lingua iniziale, come nell'app gemella. Altre lingue da valutare.

## Sequenza proposta per il lavoro

1. Completare le decisioni aperte, concordare il perimetro iniziale e pochi flussi/schizzi per i tre formati di schermo, mantenendo il filtro client-side già deciso.
2. Preparare progetto, identità dell'app, controllo del contratto e nucleo di autenticazione; verificare accesso e sessione.
3. Realizzare un percorso di lettura completo: Home → carosello/dettaglio → profilo, con paginazione, content warning e accessibilità.
4. Aggiungere pubblicazione fotografica e interazioni secondo le priorità concordate; verificare errori e conservazione della bozza.
5. Collaudare su simulatori, Mac e istanza reale, distinguendo compilazione, test automatici e verifica del comportamento effettivo.

Le fasi successive al primo prototipo richiederanno uno scope concreto prima di essere implementate. Le idee più ampie di questo documento non ampliano il perimetro del giro attuale.
