# Garmin Fenix 6 Pro Watchface

Watchface Connect IQ per **Garmin Fenix 6 Pro** con layout **"Croce"**: quattro archi di progresso lasciano quattro varchi sui punti cardinali, e ogni dato ha un posto fisso.

---

## Cosa mostra

### Centro del quadrante

| Elemento | Descrizione |
|----------|-------------|
| Secondi | Numero arancio sopra l'orario, solo quando l'orologio è "sveglio" (high-power mode) |
| Orario | Ora corrente in formato 24h o 12h (segue l'impostazione dell'orologio) |
| Barra dei secondi | Sotto l'orario: barra arancio con pallino in punta che avanza nel minuto; in risparmio energetico diventa una linea blu fissa |
| Data | Giorno della settimana abbreviato + `GG/MM` (es. `DOM 06/12`) |
| Fase lunare 🌙 | Glifo vettoriale della fase corrente (calcolo astronomico, aggiornato una volta al giorno; orientato secondo l'emisfero) |
| Telefono connesso 📱 | Icona accanto alla luna, mostrata **solo** quando il telefono è connesso (altrimenti la luna resta centrata) |

### Archi di progresso (quadranti)

| Quadrante | Arco | Valore |
|-----------|------|--------|
| Alto-sinistra | Batteria 🔋 (verde, giallo ≤ 40%, rosso ≤ 20%) | Percentuale + giorni di autonomia stimati (`78% 9g`) |
| Alto-destra | Passi 👣 rispetto all'obiettivo giornaliero (azzurro) | Passi di oggi (`8.432`), in verde all'obiettivo |
| Basso-destra | Piani saliti 🪜 rispetto all'obiettivo (viola) | `saliti/obiettivo`, in verde all'obiettivo |
| Basso-sinistra | Minuti di attività intensa ⚡ della settimana (arancio) | `minuti/obiettivo` (i minuti vigorosi contano doppio), in verde all'obiettivo |

### Varchi cardinali

| Posizione | Informazione |
|-----------|-------------|
| Alto (12) | Icona meteo + `attuale · min/max` |
| Destra (3) | Frequenza cardiaca ❤ |
| Sinistra (9) | Altitudine ▲ (m o ft) |
| Basso (6) | Prossima alba 🌅 e tramonto 🌇 |

### Anello delle fasi del giorno

Attorno al bordo è presente un **anello 24h delle fasi del giorno**: archi colorati mostrano la durata di notte (**blu**), crepuscolo civile (**rosso**) e luce piena (**giallo**), calcolati in base ad alba/tramonto. Una **barretta bianca** evidenzia l'ora corrente.

Tutti i colori appartengono alla palette a 64 colori del display MIP.

---

## Compatibilità

- **Garmin Fenix 6 Pro** (display radiale 260×260)
- Richiede **Garmin Connect IQ 4.x** o superiore
- Sincronizzazione con **Garmin Connect** per il meteo

---

## Installazione

1. Apri l'app **Garmin Connect** sul tuo smartphone.
2. Cerca la watchface *Fenix Watchface* nel **Connect IQ Store**.
3. Tocca **Installa**: la watchface verrà trasferita automaticamente all'orologio.
4. Sul Garmin, tieni premuto il tasto **UP** → *Imposta orologio* → scegli la watchface.

---

## Note sull'utilizzo

- **Alba/tramonto**: la posizione usata per il calcolo è ricavata dai dati meteo (località di osservazione), quindi richiede la sincronizzazione con Garmin Connect. Alla prima installazione potrebbe apparire `--:--` finché i dati meteo non sono disponibili; la posizione viene poi salvata e riutilizzata automaticamente. Il campo "alba" mostra la prossima alba (di domani se quella di oggi è già passata).
- **Fase lunare**: calcolata astronomicamente dalla sola data, senza sensori, GPS o rete; il glifo viene aggiornato una volta al giorno. Nell'emisfero sud (ricavato dalla posizione usata per alba/tramonto) il lato illuminato è invertito.
- **Meteo**: i dati meteo richiedono che l'orologio sia sincronizzato con Garmin Connect tramite Bluetooth. Temperatura e unità di misura seguono le impostazioni dell'orologio (°C / °F); se la riga `attuale · min°/max°` è troppo larga per il varco, viene mostrata in forma corta `attuale min/max`.
- **Frequenza cardiaca**: visualizza la frequenza cardiaca in tempo reale durante un'attività; a riposo mostra l'ultimo campione disponibile.
- **Minuti di attività intensa**: totale della settimana calcolato come in Garmin Connect (i minuti vigorosi contano doppio); si azzera all'inizio della settimana.
- **Piani saliti**: rilevati tramite l'altimetro barometrico del Fenix 6 Pro; il contatore si azzera ogni mezzanotte.
- **Altitudine**: ricavata dall'altimetro barometrico; mostrata in metri o piedi secondo le impostazioni dell'orologio.
- **Batteria**: oltre alla percentuale residua, viene mostrata anche la stima dell'autonomia rimanente in giorni (`g`), quando è disponibile.
- **Secondi**: numero e barra sono mostrati solo quando l'orologio è attivo; in modalità risparmio energetico restano solo l'orario e la linea blu, per non visualizzare un valore non aggiornato.
- **Consumo**: il disegno è ottimizzato per il budget energetico di una watchface. Le letture di sistema (impostazioni, meteo, attività, batteria, orario) vengono fatte **una sola volta per frame**; posizione GPS/meteo, alba/tramonto, fase lunare e stringa della data sono ricalcolati **una volta al giorno**; le coordinate delle icone vettoriali e degli estremi degli archi sono precalcolate all'avvio, così in `onUpdate` resta solo il calcolo della punta di ciascun arco di progresso.
