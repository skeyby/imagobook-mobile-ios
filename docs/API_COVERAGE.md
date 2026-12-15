# Copertura API del prototipo

Contratto di riferimento: `../openbook/docs/api/openapi.json` dalla radice del repository. Hash e inventario sono registrati in [api-baseline.json](api-baseline.json); eseguire `python3 Scripts/check_api.py` per verificarli.

| Operazione | Uso attuale |
| --- | --- |
| `POST /oauth/register` | Registrazione pubblica per istanza, nome ImagoBook e callback dedicata; nessun client secret. |
| `/oauth/authorize` | Browser di sistema, Authorization Code, scope `api`, PKCE S256 e state casuale. Il percorso è descritto nello schema di sicurezza. |
| `POST /oauth/token` | Scambio del codice e rinnovo serializzato; errori OAuth definitivi richiedono nuovo accesso. |
| `GET /rest/v1/posts` | Solo timeline personale, non Mondo e non `/me/posts`. `Link rel=next` validato e seguito senza ricostruire timestamp/cursori. Nessun filtro aggiunto al server. |

Durante il login, `invalid_client` invalida la registrazione pubblica salvata per quell'istanza e permette una nuova registrazione al prossimo tentativo esplicito. Per gli errori nella callback, destinazione e state vengono verificati prima di applicare questa invalidazione.

I post sono filtrati localmente per allegati immagine. Le dimensioni e le descrizioni alternative possono mancare; i post misti restano nel modello, mentre il carosello attuale mostra solo immagini. L'ordine degli allegati immagine è quello del server. I rilanci conservano autore originale e contesto distinti.

Nessuna richiesta condizionale o cache di risposte private persistente. Le letture richiedono una sessione attiva; errori non sono interpretati come feed vuoto. Pagine server vuote e continuazioni ripetute terminano la lettura; una pagina senza immagini non la termina. `422` sulla paginazione permette di ripartire dall'inizio.

Le altre operazioni del contratto non sono integrate. Non sono eseguite richieste per dettagli, commenti, profili, metadati istanza o interazioni in questo giro.
