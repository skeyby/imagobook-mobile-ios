# Review del supporto video

Review del 18–19 dicembre 2026 sull'estensione video di Home e profili, rispetto al prototipo fotografico. La [review generale precedente](REVIEW_CURRENT.md) descrive il resto del client.

## Esito

Nessun problema bloccante irrisolto rilevato nel perimetro del supporto video dopo le correzioni. Filtro e paginazione rimangono condivisi con i feed fotografici; trasporto API e repository gemelli non sono stati modificati.

## Correzioni della review

- **Controlli sovrapposti:** i pulsanti audio e chiusura dell'app occupavano gli stessi angoli dei comandi nativi AVKit per fullscreen e volume. Sono ora centrati in alto, lasciando utilizzabili i comandi nativi. Il primo tocco continua a rendere disponibile l'audio.
- **Accessibilità degli overlay:** nascondere autore, cuore e frecce con opacità e modificatori di accessibilità lasciava l'autore nell'albero nativo durante i controlli video. Gli overlay sono ora rimossi finché i controlli sono aperti e ripristinati alla chiusura, senza cambiare il riquadro del carosello.
- **Fullscreen e background:** la vista inline può scomparire quando AVKit passa a tutto schermo, interrompendo i suoi osservatori dello stato della scena. Pausa e reset dell'audio sono ora gestiti dalla scena dell'app, con blocco dell'autoplay finché è inattiva. La superficie AVKit non viene ricreata cambiando modalità e non riceve più il modificatore di hit testing della vista inline, che interferiva con i controlli in fullscreen; il pulsante trasparente già gestisce i tocchi a controlli nascosti.
- **Caroselli Mac:** ogni pagina ospitata da `NSHostingController` riceve esplicitamente `AppStore`, viewport, visibilità del feed e stato della scena. La nuova radice SwiftUI non deve dipendere dall'ereditarietà dell'ambiente della lista esterna per accedere al player.
- **Transizione fullscreen annullata:** anche una presentazione annullata rilascia il vincolo che mantiene il player durante il fullscreen; non può bloccare la scelta dei video successivi.
- **Riuso:** riconoscimento dei MIME type centralizzato in `Media`; Home e profili continuano a usare gli stessi feed, celle, caroselli, player e stato dei Mi piace. Nessuna dipendenza aggiuntiva o modifica ai repository gemelli.

## Aree controllate

| Area | Comportamento verificato nel codice |
| --- | --- |
| Contratto e filtro | Allegati `image/*` e `video/*`, inclusi post con soli video; ordine originale e metadati degli altri allegati conservati. Pagine e continuazioni REST invariate. |
| Dimensioni | Foto e video a tutta larghezza con lo stesso bordo, raggio e distanziamento. Dimensioni API provvisorie, poi proporzioni effettive del media caricato, anche quando mancano nell'API. |
| Riproduzione | Un solo `AVPlayer`, creato per il video selezionato e visibile; pagine nascoste senza player. Stato iniziale muto, caricamento e errore distinti, retry esplicito. |
| Ciclo di vita | Rilascio fuori dal feed o cambiando pagina, pausa/audio disattivato in background, reset al cambio sessione. Fullscreen protetto durante la transizione. |
| Interazioni | Tocco per i controlli audio, doppio tocco per il Mi piace a controlli nascosti; paging e frecce usano la selezione condivisa. Stato delle reazioni confermato dal server. |
| Content Warning | Nessun player prima del consenso. Solo prima anteprima immagine sfocata; copertura generica quando l'URL di anteprima video coincide con il filmato. Modifiche ad avviso o allegati richiedono un nuovo consenso. |
| Trasporto | Media senza Bearer token; URL video e relative anteprime limitati a HTTP(S), senza credenziali incorporate. Nessuna modifica ad ATS, OAuth o trasporto API autenticato. |

## Verifiche finali

- Controllo API riuscito contro il contratto locale OpenBook; baseline invariata.
- `swift test`: **50 test in 7 suite** superati dopo le correzioni.
- **7 prove native iPhone Simulator** superate con clip locali: autoplay muto e proporzioni effettive senza dimensioni API, audio e Mi piace, caroselli misti e pagine nascoste, scroll/background, Content Warning con/senza poster separato, errore con retry, navigazione Home/profilo e fullscreen. Sei casi sono passati nel giro completo; il caso fullscreen è passato nella ripetizione finale dopo aver corretto l'aspettativa del test sulla pausa applicata da AVKit alla chiusura esplicita. Quest'ultimo verifica anche controlli non sovrapposti, overlay esclusi dall'accessibilità e identità del player conservata con ripresa inline e audio muto.
- Build **Release iOS Simulator e macOS** riuscite senza avvisi di compilazione, con firma disabilitata. Build Debug iOS con firma locale riuscita per l'esecuzione nel simulatore.
- Riferimenti e fasi Xcode, contenuto da committare e controlli degli spazi bianchi verificati.

## Limiti del collaudo

I test core sono nel repository e usano trasporto simulato. Le prove native usano un harness temporaneo separato, clip sintetiche locali e iPhone Simulator: non costituiscono un target UI test riproducibile in CI. iPad e macOS sono verificati tramite compilazione, senza un collaudo interattivo video su quelle piattaforme.

Non sono verificati i codec e i server multimediali di un'istanza reale, AirPlay, interruzioni audio da chiamate, dispositivi fisici o firma di distribuzione. Gli errori di riproduzione restano gestiti dal player nativo con retry esplicito.
