# Copertura API del prototipo

Contratto di riferimento: `../openbook/docs/api/openapi.json` dalla radice del repository. Hash e inventario sono registrati in [api-baseline.json](api-baseline.json); eseguire `python3 Scripts/check_api.py` per verificarli.

| Operazione | Uso attuale |
| --- | --- |
| `POST /oauth/register` | Registrazione pubblica per istanza, nome ImagoBook e callback dedicata; nessun client secret. |
| `/oauth/authorize` | Browser di sistema, Authorization Code, scope `api`, PKCE S256 e state casuale. Il percorso è descritto nello schema di sicurezza. |
| `POST /oauth/token` | Scambio del codice e rinnovo serializzato; errori OAuth definitivi richiedono nuovo accesso. |
| `GET /rest/v1/me` | Identità dell'account autenticato dal contenitore `myPerson`: avatar nel menu e collegamento al proprio profilo. Nessuna identità dedotta dalla timeline. Risposta `200` con identificativo valido; errori mostrati nel menu con retry esplicito. |
| `GET /rest/v1/posts` | Solo timeline personale, non Mondo e non `/me/posts`. `Link rel=next` validato e seguito senza ricostruire timestamp/cursori. Nessun filtro aggiunto al server. |
| `GET /rest/v1/persons/{personId}` | Profilo aperto dall'autore: avatar, nick, nome e biografia. Verifica dell'identità restituita; copertina e campi aggiuntivi non sono visualizzati né caricati come media. |
| `GET /rest/v1/persons/{personId}/follow` | Stato in uscita del proprio account. Solo una risposta valida con `200` e `followStatus=none` abilita la richiesta. Un errore o uno stato sconosciuto non indica assenza di follow. |
| `PUT /rest/v1/persons/{personId}/follow` | Richiesta esplicita senza corpo. Con `200` o `201` si mostra lo stato restituito, `pending` o `accepted`. Nessun reinvio automatico, ritiro o unfollow. |
| `GET /rest/v1/persons/{personId}/posts` | Galleria verticale dello stesso profilo, `sort=postTimelineAt`, `direction=desc`, senza `engine` o `limit`. Riusa filtro fotografico e paginazione della Home, validando origine, percorso del profilo e parametri di continuazione. |
| `GET /rest/v1/posts/{postId}/comments` | Thread in lettura, `limit=20`, `sort=commentPublishedAt`, `direction=asc`. Link validato per origine, percorso del post, parametri e cursore `after`; nessun `afterAt`. Tutte le risposte rimangono nel modello con `commentParentId`. |
| `GET /rest/v1/search` | Risoluzione al tocco delle menzioni complete con `q=@nome@dominio`, `type=profile`; non paginata. Corrispondenza esatta username/dominio, nessun risultato arbitrario o ambiguo. Poi rilegge il profilo per ID e verifica nuovamente l’handle. |
| `GET /rest/v1/hashtags/{tag}/posts` | Stream fotografico dell’hashtag canonico, `sort=postPublishedAt`, `direction=desc`, `limit=20`. Link `after` validato e seguito, senza `afterAt`, `engine`, cursori derivati o importazioni remote. Stesso filtro locale immagini/video e gestione dei like. |
| `PUT /rest/v1/posts/{postId}/like` | Aggiunge Mi piace; successo solo con `201` o `204`, senza corpo richiesta/risposta. |
| `DELETE /rest/v1/posts/{postId}/like` | Rimuove Mi piace; successo solo con `204`, incluso like già assente. `404` rimane un errore. |
| `GET /rest/v1/posts/{postId}` | Rilegge stato e conteggi dopo una reazione o su recupero esplicito, con `200` e verifica dell'identità del post restituito. Alimenta anche il dettaglio canonico aperto dalla linguetta, verificando l’identità e mantenendo condivisi i Mi piace. |

Durante il login, `invalid_client` invalida la registrazione pubblica salvata per quell'istanza e permette una nuova registrazione al prossimo tentativo esplicito. Per gli errori nella callback, destinazione e state vengono verificati prima di applicare questa invalidazione.

I post sono filtrati localmente per allegati `image/*` o `video/*`. Le dimensioni e le descrizioni alternative possono mancare; il carosello mostra immagini e video nell'ordine del server, conservando nel modello anche gli allegati non visualizzati. I video usano `mediaUrl`, l'eventuale immagine di anteprima usa `mediaPreviewUrl`. Le proporzioni definitive vengono dalla foto caricata o da `AVPlayerItem.presentationSize`, senza richiedere nuovi campi. I rilanci conservano autore originale e contesto distinti.

Per `postCW=true`, il client usa `postCWText` nell'avviso e carica soltanto il `mediaPreviewUrl` del primo allegato visivo per mostrarne un'immagine fortemente sfocata. Il contratto consente che questo URL coincida con `mediaUrl`: per le immagini la sfocatura è applicata dal client; per i video questa coincidenza impedisce il download dell'anteprima e lascia una copertura generica. Nessun player viene creato prima della conferma. La conferma rende disponibili carosello e altri allegati; la preview non riceve credenziali API. Nessun endpoint o filtro server aggiuntivo è richiesto.

Nessuna richiesta condizionale o cache di risposte private persistente. Le letture richiedono una sessione attiva; errori non sono interpretati come feed vuoto. Pagine server vuote e continuazioni ripetute terminano la lettura; una pagina senza immagini o video non la termina. `422` sulla paginazione permette di ripartire dall'inizio.

Il cuore usa `postMyInteractions.postLiked`. Le scritture sono serializzate per post, senza retry automatici né contatori ottimistici. Una risposta valida conferma il nuovo stato anche se la rilettura fallisce; errori di rete/5xx o successi inattesi richiedono una rilettura prima di un altro toggle. La rilettura non reinvia la scrittura. Risposte del feed iniziate prima di una reazione o di un suo esito incerto non possono sovrascriverne lo stato più recente.

Il feed del profilo conserva il cursore composito `after`/`afterAt`, inclusi precisione e fuso orario originali. Comprende anche rilanci: l'overlay continua a riferirsi all'autore originale. Per profili remoti i post sono quelli noti all'istanza, una vista parziale e non un archivio remoto completo. Metadati del profilo e lista hanno caricamenti, errori e retry distinti; `401`, `403` e `404` rimuovono i dati non più disponibili.

Le altre operazioni del contratto non sono integrate. Non sono eseguite scritture sui commenti, né richieste per metadati istanza o altre interazioni in questo giro. L'overlay autore usa il riferimento già presente nel post: il profilo completo si legge solo quando viene aperto. Gli URL di avatar, fotografie e video non ricevono credenziali API. AVKit gestisce il caricamento del filmato e i formati supportati dal sistema; un errore richiede un retry esplicito, senza cambiare l'esito delle letture REST o dei Mi piace.

L'anteprima del testo usa `postContent`, già previsto dal contratto e potenzialmente vuoto o contenente Markdown, con `postUri` come base per i link relativi. Il limite di tre righe è soltanto di presentazione: il testo originale non viene modificato o troncato nel modello. Il CW copre anche questa anteprima; cambiarne il testo richiede un nuovo consenso. Nascondere di nuovo il contenuto è un'azione locale senza scritture REST.

La lettura dei commenti avviene soltanto nel dettaglio e dopo il consenso CW applicabile alla rappresentazione canonica. Risposte di altri post e status inattesi vengono rifiutati. Pagine vuote e cursori ripetuti fermano la paginazione; errori richiedono retry esplicito e `422` permette di ripartire. La compatibilità con istanze precedenti distingue `405`/`501` da errori di accesso e transitori; per un `404` il client rilegge il post prima di dichiarare i commenti non supportati. Le fixture di commento e pagina provengono dagli esempi dell'OpenAPI corrente. Non vengono usati ETag o risposte private persistenti.

Le menzioni e gli hashtag vengono individuati localmente nel Markdown delle descrizioni e non avviano richieste finché non vengono selezionati. Restano sotto il CW insieme al testo. I link social della preview hanno destinazioni native distinte dall’apertura del post; link esterni nel dettaglio non ricevono credenziali API. Gli esempi ufficiali di ricerca e feed hashtag sono inclusi nelle fixture, senza modificare la baseline del contratto. Hashtag non disponibili (`404`) o non supportati (`405`/`501`) mostrano un errore, senza simulare risultati vuoti.
