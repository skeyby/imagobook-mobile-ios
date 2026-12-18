# Review finale

Review del 18 dicembre 2026 sull'intero client: accesso, sessione, API, feed fotografici, caroselli, Mi piace, Content Warning, profili, menu e testata Home. Include l'ultima modifica che usa il nome del profilo come titolo della pagina, senza duplicarlo sotto il nick. La [review iniziale](REVIEW.md) resta separata.

## Esito

Nessun problema bloccante irrisolto rilevato nel perimetro del prototipo dopo le correzioni. La divisione tra interfaccia SwiftUI e core indipendente è coerente; Home, profili altrui e proprio profilo condividono le stesse logiche fotografiche e di reazione. Non sono state introdotte dipendenze o modifiche ai repository gemelli.

## Correzioni e pulizia consolidate

- **Content Warning aggiornati:** il consenso è associato all'avviso e agli allegati effettivi. Un refresh che li cambia ripristina la copertura; il vecchio booleano per identificativo poteva svelare nuovi allegati senza un'altra conferma. La sola prima anteprima può essere caricata già sfocata, secondo la successiva richiesta dell'utente.
- **Sessioni e account:** una generazione impedisce a vecchi risultati, errori e conclusioni di caricamento di aggiornare l'account nuovo. Le reazioni condivise vengono azzerate al cambio sessione e proteggono le scritture più recenti dalle letture precedenti.
- **Client API condiviso:** anche la Home riceve esplicitamente il client di `AppStore`, come profili e reazioni, invece di costruire un trasporto separato nel proprio inizializzatore.
- **Riuso:** `PersonAvatarView` serve menu, overlay e profili; `PersonProfile` carica sia `/me` sia i profili. Rimossi alias e helper non utilizzati, mantenendo i metadati REST. Il filtro del feed viene calcolato una volta per aggiornamento della lista.
- **Titoli dei profili:** nome nella barra nativa per tutti i profili; sotto l'avatar il nick è seguito direttamente dalla biografia. Il fallback per un nome vuoto è il nome utente.

## Responsabilità condivise

| Responsabilità | Componenti |
| --- | --- |
| Lista, celle, caricamento progressivo, errori e refresh | `PhotoPostList`, per Home e profili. |
| Sorgente, filtro immagini, deduplicazione e continuazioni | `PhotoFeed`, `PhotoFeedSource`, `PostTimeline`, con stato distinto per ciascun feed. |
| Immagini, proporzioni, paging e gesti | `PhotoCarouselView`, `FullWidthPhoto` e pager nativo per piattaforma. |
| Reazioni e recupero dopo errori | Un unico `PostLikes` in `AppStore`. |
| Account corrente e metadati dei profili | `PersonProfile`, con sorgenti `.currentAccount` e `.person`. |
| Avatar, menu e Content Warning | `PersonAvatarView`, `AccountMenuView`, `PhotoContentWarningView`. |

## Aree controllate

- **Accesso:** PKCE S256, callback e state, registrazione pubblica per istanza, recupero da client rifiutato, token solo in Keychain e rinnovo serializzato. Rotazione, fallimenti di salvataggio e sessioni invalidate sono coperti dai test core.
- **Trasporto:** richieste autenticate senza redirect, sessione effimera, continuazioni vincolate a origine, percorso, sorgente e parametri ammessi. Avatar e fotografie usano un caricamento separato senza Bearer token.
- **Paginazione:** filtro client-side senza cambiare pagine o cursori server; conservazione di precisione e fuso orario; avanzamento attraverso pagine senza foto; stop su pagine vuote o continuazioni ripetute; errori e restart espliciti.
- **Mi piace:** serializzazione per post, nessun contatore ottimistico, gestione di risposte vuote e `404` come errore. Un esito incerto richiede una lettura prima di un altro toggle; non viene reinviata automaticamente la scrittura.
- **Profili:** verifica dell'identità restituita, errori distinti dal vuoto, autori originali separati dai rilanci e vista remota parziale. Markdown nativo per la biografia, schemi dei link ammessi e immagini Markdown come testo alternativo collegato.
- **Contenuti protetti:** sfocatura applicata fin dalla creazione della prima anteprima; carosello, altre foto e azioni non sono creati sotto la copertura. Riquadro interamente attivabile, esclusione della preview dall'accessibilità e fallback per testo o anteprima mancanti. Il contratto consente che URL dell'anteprima e dell'originale coincidano.
- **Interfaccia:** immagini a tutta larghezza con proporzioni effettive, spaziatura e bordi adattivi; selezione unica per foto, swipe, frecce e contatore. Menu con avatar e nome su una riga entro la larghezza disponibile. Testata Imago indipendente dall'avatar flottante, senza modificare il viewport quando scompare; Reduce Motion e ritorno dal profilo conservano il comportamento atteso.
- **Progetto:** riferimenti e fasi Xcode, target minimi, identità dell'app e documentazione. Nessun percorso personale, credenziale reale o artefatto di collaudo aggiunto ai file da committare.

## Verifiche finali

- Controllo API riuscito contro il contratto locale OpenBook; baseline invariata.
- `swift test`: **48 test in 7 suite** superati con fixture e trasporto simulato.
- **13 controlli nativi iOS Simulator** superati con dati sintetici, inclusi titoli dei profili propri/altrui senza nome duplicato, like condivisi, paginazione, Content Warning, menu e testata a scomparsa. Undici casi sono passati nel giro completo e due sono stati ripetuti dopo aver corretto assunzioni dei test sui riquadri di accessibilità e sulle dimensioni fisse; nessun ulteriore cambiamento al codice di produzione è stato necessario.
- Build **Release iOS Simulator e macOS** riuscite senza nuovi avvisi di compilazione, con firma disabilitata. Build Debug iOS con firma locale riuscita per l'esecuzione nel simulatore.
- Riferimenti Xcode e controlli degli spazi bianchi riusciti.

## Limiti del collaudo

La suite core è nel repository. I controlli nativi usano un harness temporaneo separato: lo schema principale non contiene ancora un target UI test riproducibile in CI. Le verifiche interattive correnti sono su iPhone Simulator; iPad e macOS sono stati compilati.

Non sono stati ripetuti login o scritture contro un account reale, prove di guasto del Keychain su dispositivo fisico o verifiche della firma di distribuzione. La compilazione unsigned e le mutazioni simulate non attestano queste condizioni.
