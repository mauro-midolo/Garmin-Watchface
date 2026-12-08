// Costanti di layout "Croce" per il display 260x260 del Fenix 6 Pro.
//
// Quattro archi di progresso (uno per quadrante) lasciano quattro varchi sui
// punti cardinali. Tutte le posizioni sono offset dal centro dello schermo,
// così la disposizione si legge e si modifica in un punto solo; la geometria
// derivata è calcolata una volta sola in FenixWatchfaceView.onLayout.
module Layout {

    // ----- Anello esterno 24h -----
    const RING_INSET = 3;    // raggio dell'anello = centro - 3
    const RING_PEN   = 5;

    // ----- Archi di progresso -----
    const ARC_INSET = 17;    // raggio degli archi = centro - 17
    const ARC_PEN   = 6;
    const ARC_SPAN  = 50;    // ampiezza di ogni arco, in gradi
    // Inizio di ogni arco in gradi orari (0 = ore 12, senso orario): i varchi
    // di 40° restano centrati su 0°, 90°, 180°, 270°.
    const ARC_BATTERY_DEG   = 290;   // alto-sinistra
    const ARC_STEPS_DEG     = 20;    // alto-destra
    const ARC_FLOORS_DEG    = 110;   // basso-destra
    const ARC_INTENSITY_DEG = 200;   // basso-sinistra

    // ----- Campi -----
    // Ogni campo ha l'icona ICON_DY sopra la sua ancora e il valore VALUE_DY
    // sotto: stessa spaziatura per tutti. Le ancore sono speculari.
    const ICON_DY  = -9;
    const VALUE_DY = 8;
    const TOP_X    = 60;    // quadranti superiori: (±TOP_X, -TOP_Y)
    const TOP_Y    = 64;
    const BOT_X    = 58;    // quadranti inferiori: (±BOT_X, +BOT_Y)
    const BOT_Y    = 57;
    const SIDE_X   = 98;    // varchi laterali FC / quota: (±SIDE_X, 0)
    const WEATHER_DY  = -111;  // icona meteo nel varco superiore
    const WEATHER_TEXT_DY = 17; // riga "attuale · min/max" sotto l'icona
    const WEATHER_MAX_W   = 90; // oltre si usa la forma corta
    const SUN_DY      = 84;    // riga dell'alba; il tramonto è SUN_ROW_H sotto
    const SUN_ROW_H   = 16;
    const SUN_ICON    = 11;

    // ----- Colonna centrale (offset verticali dal centro) -----
    // I secondi stanno sulla riga dei valori dei quadranti superiori.
    const SECONDS_DY  = -56;
    const TIME_DY     = -18;
    const BAR_DY      = 7;     // barra dei secondi / separatore
    const BAR_HALF_W  = 50;
    const DATE_DY     = 23;
    const STATUS_DY   = 43;    // luna e telefono
    const STATUS_DX   = 12;    // luna a sinistra, telefono a destra
    const MOON_R      = 7;
    const PHONE_W     = 9;
    const PHONE_H     = 15;
}
