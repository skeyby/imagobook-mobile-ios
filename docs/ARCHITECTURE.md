# Architettura del prototipo

Un'app SwiftUI per iOS/macOS e un modulo `OpenBookCore` indipendente dall'interfaccia. Il modulo è compilato sia da SwiftPM per i test sia dal target framework Xcode per l'app; non dipende dal checkout della gemella.

## Accesso e sessione

`AppStore`, `BrowserAuthentication`, `KeychainStore`, `OAuth`, `Instance` e `CredentialRenewal` derivano dalla gemella, limitati al perimetro del prototipo. Il login registra e riusa un client pubblico per istanza, apre il browser di sistema con PKCE S256 e verifica callback e state prima dello scambio. Identità OAuth, bundle e servizio Keychain sono specifici di ImagoBook. Il rinnovo è serializzato, conserva il refresh token precedente se non ruotato e rifiuta risultati di sessioni invalidate. La disconnessione è locale.

Le API usano una sessione effimera senza cookie/cache privata persistente e senza redirect con credenziali. Il feed segue solo link della stessa origine e dello stesso percorso/engine/ordine, con parametri ammessi. Le immagini sono caricate separatamente da `AsyncImage`, senza Bearer token e con le politiche di cache del sistema.

Se il login riceve `invalid_client` nello scambio token o in una callback con state valido, elimina solo il client ID pubblico dell'istanza rifiutata. Un nuovo tentativo esplicito registra nuovamente l'app; non ci sono retry automatici. Callback con state errato o errori duplicati non provocano questa invalidazione. L'inizio di un nuovo accesso azzera il precedente messaggio d'errore.

## Timeline e fotografie

`APIClient.timeline` chiede esclusivamente `engine=timeline`, `sort=postTimelineAt`, `direction=desc`, `limit=20`. `PostTimeline` conserva i post delle pagine originali, elimina duplicati e interrompe continuazioni ripetute. `PhotoFeed.posts` seleziona i post con almeno un allegato `image/*`, senza cambiare ordinamento, cursori o metadati degli altri allegati.

Ogni caricamento continua automaticamente attraverso eventuali pagine prive di nuove fotografie, fino a trovare immagini o terminare la sorgente. L'ultima foto della lista richiede la pagina successiva quando entra nell'area caricata dalla lista lazy; il task è aggiornato con il link di continuazione del server. L'avanzamento non dipende da una riga trasparente in fondo al feed. Il caricamento iniziale parte solo se il feed non è già stato letto. Non ci sono soglie arbitrarie o pulsanti di continuazione. Le richieste sono serializzate; cancellazioni non aggiornano lo stato, errori richiedono retry esplicito e un cursore rifiutato con `422` offre una ripartenza.

La Home contiene una sola lista verticale di fotografie a tutta larghezza, con 3 pixel fisici di spazio tra post (`3 * pixelLength`) e sfondo bianco in tema chiaro o nero in tema scuro. Non sono presenti intestazioni autore/rilancio o margini delle schede. Un post con più fotografie usa scroll orizzontale paginato e pulsanti precedente/successiva sovrapposti all'immagine. Ogni foto caricata è misurata alla larghezza disponibile senza vincolarne l'altezza; il carosello segue il rapporto effettivo della foto selezionata. Le dimensioni API o il fallback quadrato servono solo durante il caricamento: non determinano il riquadro definitivo quando mancano dati o l'anteprima ha proporzioni diverse. La visualizzazione conserva l'immagine completa senza ritaglio.

Un content warning impedisce di creare il carosello prima della conferma. Autore originale e contesto del rilancio restano nel modello; l'autore è disponibile come metadato di accessibilità, senza intestazioni visibili. Descrizione e conversazione saranno introdotte nel futuro dettaglio.

Il carosello usa un'unica selezione per foto mostrata, swipe, frecce e contatore. Su iPhone/iPad il paging è gestito da `TabView` in stile pagina; su Mac da `NSPageController` in modalità striscia orizzontale, completando le transizioni native e riportando la pagina selezionata a SwiftUI. L'altezza dipende dall'immagine selezionata e le misure ricevute vengono aggiornate solo quando cambiano effettivamente. Una singola foto non crea un pager. La selezione resta valida anche se cambia l'elenco degli allegati e le animazioni dei comandi rispettano Reduce Motion.

Ogni post fotografico riprende dalla gemella gli angoli delle immagini a raggio 4 e il bordo interno da un pixel fisico (`pixelLength`). Il bordo usa il colore primario con opacità 0,035 in tema chiaro e 0,05 in tema scuro, con lo stesso fondo tenue della gemella. La decorazione non aggiunge margini e non intercetta swipe o pulsanti del carosello.

I test automatici verificano OAuth, rinnovo/rotazione/cancellazione della sessione, trasporto simulato, filtro immagini, continuazioni originali, pagine senza foto, duplicati, errori e link non attendibili. Non sostituiscono il collaudo con un account reale.
