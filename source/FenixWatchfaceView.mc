using Toybox.WatchUi as Ui;
using Toybox.Graphics as Gfx;
using Toybox.System as Sys;
using Toybox.Lang;
using Toybox.Math;
using Toybox.Time;
using Toybox.Time.Gregorian;
using Toybox.ActivityMonitor;
using Toybox.Activity;
using Toybox.Application as App;
using Toybox.Weather;
using Toybox.Position;

// Layout "Croce": anello esterno 24h delle fasi del giorno, quattro archi di
// progresso (batteria, passi, piani, minuti intensi) separati da quattro varchi
// sui punti cardinali che ospitano meteo (alto), FC (destra), quota (sinistra)
// e alba/tramonto (basso). Al centro ora, secondi, data, luna e telefono.
class FenixWatchfaceView extends Ui.WatchFace {

    // Stato di alimentazione: true quando l'orologio è "sveglio" e onUpdate
    // viene chiamato ogni secondo (high-power mode); false in low-power mode,
    // quando onUpdate è chiamato al più una volta al minuto. I secondi vengono
    // mostrati solo quando isAwake è true, cioè quando sono effettivamente
    // aggiornati in tempo reale.
    hidden var isAwake = true;

    hidden var lastSunCalcDay = -1;
    hidden var cachedSunrise = null;
    hidden var cachedSunset = null;
    hidden var cachedTomorrowSunrise = null;
    hidden var cachedCivilDawn = null;
    hidden var cachedCivilDusk = null;

    // Cache della fase lunare: ricalcolata una sola volta al giorno (vedi
    // ensureMoonData). cachedMoonFraction = frazione illuminata del disco
    // (0 = novilunio, 1 = plenilunio); cachedMoonWaxing = true se la luna è
    // crescente (limbo illuminato a destra, convenzione emisfero nord);
    // cachedMoonPhaseIndex = indice 0..7 della fase canonica.
    hidden var lastMoonCalcDay = -1;
    hidden var cachedMoonFraction = 0.0;
    hidden var cachedMoonWaxing = true;
    hidden var cachedMoonPhaseIndex = 0;

    // Mese sinodico medio (giorni tra due noviluni consecutivi): periodo del
    // ciclo delle fasi lunari usato per il calcolo astronomico.
    const SYNODIC_MONTH = 29.530588853;

    // Palette: solo colori della palette a 64 colori del display MIP
    // (componenti RGB in 0x00 / 0x55 / 0xAA / 0xFF).
    const C_TRACK    = 0x555555;   // binario grigio degli archi
    const C_BATTERY  = 0x55FF55;   // verde
    const C_STEPS    = 0x00AAFF;   // azzurro
    const C_FLOORS   = 0xAA55FF;   // viola
    const C_INTENS   = 0xFFAA00;   // arancio (minuti intensi e secondi)
    const C_DATE     = 0x55AAFF;   // azzurro chiaro (data, telefono)
    const C_SEP      = 0x0055AA;   // separatore blu in low-power

    // Archi di progresso: inizio (gradi orari, 0 = ore 12, senso orario) e
    // ampiezza. I varchi di 40° restano centrati sui quattro punti cardinali.
    const ARC_SPAN  = 50;
    const ARC_PEN   = 6;

    // Griglia dei campi: ogni campo ha l'icona ICON_DY sopra la sua ancora e
    // il valore VALUE_DY sotto, così tutte le coppie icona/valore hanno la
    // stessa spaziatura. Le ancore sono speculari sinistra/destra.
    const ICON_DY  = -9;
    const VALUE_DY = 8;
    const TOP_X    = 60;   // quadranti superiori: (±TOP_X, -TOP_Y)
    const TOP_Y    = 64;
    const BOT_X    = 58;   // quadranti inferiori: (±BOT_X, +BOT_Y)
    const BOT_Y    = 57;
    const SIDE_X   = 98;   // varchi laterali (FC / quota): (±SIDE_X, 0)

    // Geometria dello schermo, calcolata una sola volta in onLayout
    hidden var screenW = 0;
    hidden var screenH = 0;
    hidden var centerX = 0;
    hidden var centerY = 0;
    hidden var ringR = 127;   // raggio dell'anello 24h delle fasi del giorno
    hidden var arcR  = 113;   // raggio degli archi di progresso

    // Stringhe localizzate, caricate una sola volta in onLayout
    hidden var dayNames = null;
    hidden var daysSuffix = "g";

    function initialize() {
        WatchFace.initialize();
    }

    // onLayout: eseguito una sola volta. Calcola la geometria dello schermo e
    // carica le stringhe dalle risorse (mai in onUpdate).
    function onLayout(dc) {
        screenW = dc.getWidth();
        screenH = dc.getHeight();
        centerX = screenW / 2;
        centerY = screenH / 2;
        ringR = centerX - 3;
        arcR  = centerX - 17;

        dayNames = [
            Ui.loadResource(Rez.Strings.DaySun),
            Ui.loadResource(Rez.Strings.DayMon),
            Ui.loadResource(Rez.Strings.DayTue),
            Ui.loadResource(Rez.Strings.DayWed),
            Ui.loadResource(Rez.Strings.DayThu),
            Ui.loadResource(Rez.Strings.DayFri),
            Ui.loadResource(Rez.Strings.DaySat)
        ];
        daysSuffix = Ui.loadResource(Rez.Strings.DaysSuffix);
    }

    // onShow: la watchface torna visibile → aggiorniamo la cache del sole
    // (i dati di alba/tramonto potrebbero essere cambiati).
    function onShow() {
        ensureSunData();
    }

    function onHide() {}

    // onExitSleep: l'orologio torna in high-power mode → onUpdate sarà chiamato
    // ogni secondo. Riattiviamo la visualizzazione dei secondi.
    function onExitSleep() {
        isAwake = true;
        Ui.requestUpdate();
    }

    // onEnterSleep: l'orologio passa in low-power mode → onUpdate non sarà più
    // chiamato ogni secondo. Nascondiamo i secondi (non sarebbero aggiornati in
    // tempo reale) e forziamo un ultimo redraw per rimuoverli dallo schermo.
    function onEnterSleep() {
        isAwake = false;
        Ui.requestUpdate();
    }


    function onUpdate(dc) {
        var cx = centerX;
        var cy = centerY;

        // Dati semi-statici: alba/tramonto e fase lunare, ricalcolati solo al
        // cambio giorno.
        ensureSunData();
        ensureMoonData();

        // Letture dei sensori fatte una sola volta per frame e condivise tra
        // archi e campi.
        var am = ActivityMonitor.getInfo();
        var stats = Sys.getSystemStats();

        // Layer 0: sfondo + anello 24h delle fasi del giorno + ora corrente
        dc.setColor(Gfx.COLOR_BLACK, Gfx.COLOR_BLACK);
        dc.clear();
        drawPhaseRing(dc, cx, cy);
        drawNowIndicator(dc, cx, cy, ringR);

        // Layer 1: archi di progresso e relativi campi (quattro quadranti)
        drawBatteryQuadrant  (dc, cx, cy, stats);
        drawStepsQuadrant    (dc, cx, cy, am);
        drawFloorsQuadrant   (dc, cx, cy, am);
        drawIntensityQuadrant(dc, cx, cy, am);

        // Layer 2: campi nei varchi cardinali
        drawFieldWeather (dc, cx, cy - 111);   // alto
        drawFieldHR      (dc, cx + SIDE_X, cy);    // destra
        drawFieldAltitude(dc, cx - SIDE_X, cy);    // sinistra
        drawFieldSunTimes(dc, cx, cy + 84);    // basso

        // Layer 3: centro
        drawCenterSeconds(dc, cx, cy);
        drawCenterTime(dc, cx, cy);
        drawSecondsBar(dc, cx, cy + 7);
        drawCenterDate(dc, cx, cy);
        drawStatusRow(dc, cx, cy + 43);
    }

    // ----- Anello 24h delle fasi del giorno (cerchio esterno) -----

    hidden function drawPhaseRing(dc, cx, cy) {
        var r = ringR;
        dc.setPenWidth(5);

        if (cachedSunrise == null || cachedSunset == null) {
            dc.setColor(Gfx.COLOR_BLUE, Gfx.COLOR_TRANSPARENT);
            dc.drawCircle(cx, cy, r);
            dc.setPenWidth(1);
            return;
        }

        var sr   = momentToLocalMin(cachedSunrise);
        var ss   = momentToLocalMin(cachedSunset);
        var dawn = (cachedCivilDawn != null) ? momentToLocalMin(cachedCivilDawn) : sr;
        var dusk = (cachedCivilDusk != null) ? momentToLocalMin(cachedCivilDusk) : ss;

        drawPhaseArc(dc, cx, cy, r, 0,    dawn, Gfx.COLOR_BLUE);
        drawPhaseArc(dc, cx, cy, r, dawn, sr,   Gfx.COLOR_RED);
        drawPhaseArc(dc, cx, cy, r, sr,   ss,   Gfx.COLOR_YELLOW);
        drawPhaseArc(dc, cx, cy, r, ss,   dusk, Gfx.COLOR_RED);
        drawPhaseArc(dc, cx, cy, r, dusk, 1440, Gfx.COLOR_BLUE);
        dc.setPenWidth(1);
    }

    hidden function drawPhaseArc(dc, cx, cy, radius, startMin, endMin, color) {
        if (endMin - startMin < 1) { return; }
        var ga = normDeg(90.0 - (startMin / 4.0));
        var gb = normDeg(90.0 - (endMin   / 4.0));
        dc.setColor(color, Gfx.COLOR_TRANSPARENT);
        dc.drawArc(cx, cy, radius, Gfx.ARC_CLOCKWISE, ga, gb);
    }

    hidden function drawNowIndicator(dc, cx, cy, radius) {
        var clock = Sys.getClockTime();
        var nowMin = clock.hour * 60 + clock.min;
        var rad = (nowMin / 4.0) * Math.PI / 180.0;
        var sinA = Math.sin(rad);
        var cosA = Math.cos(rad);

        dc.setColor(Gfx.COLOR_BLACK, Gfx.COLOR_TRANSPARENT);
        dc.setPenWidth(7);
        dc.drawLine(cx + (radius - 8) * sinA, cy - (radius - 8) * cosA,
                    cx + (radius + 8) * sinA, cy - (radius + 8) * cosA);

        dc.setColor(Gfx.COLOR_WHITE, Gfx.COLOR_TRANSPARENT);
        dc.setPenWidth(3);
        dc.drawLine(cx + (radius - 6) * sinA, cy - (radius - 6) * cosA,
                    cx + (radius + 6) * sinA, cy - (radius + 6) * cosA);
        dc.setPenWidth(1);
    }

    hidden function momentToLocalMin(moment) {
        var info = Gregorian.info(moment, Time.FORMAT_SHORT);
        return info.hour * 60 + info.min;
    }

    hidden function normDeg(d) {
        while (d < 0.0)    { d += 360.0; }
        while (d >= 360.0) { d -= 360.0; }
        return d;
    }

    // ----- Archi di progresso -----

    // Disegna un arco di progresso con estremi arrotondati: binario grigio
    // per tutta l'ampiezza e riempimento colorato in senso orario a partire
    // da startDeg (gradi orari: 0 = ore 12). frac viene limitato a [0, 1].
    hidden function drawGauge(dc, startDeg, frac, color) {
        if (frac < 0.0) { frac = 0.0; }
        if (frac > 1.0) { frac = 1.0; }
        var endDeg = startDeg + ARC_SPAN;
        var fillDeg = startDeg + ARC_SPAN * frac;

        dc.setPenWidth(ARC_PEN);
        dc.setColor(C_TRACK, Gfx.COLOR_TRANSPARENT);
        dc.drawArc(centerX, centerY, arcR, Gfx.ARC_CLOCKWISE,
            normDeg(90.0 - startDeg), normDeg(90.0 - endDeg));
        drawArcCap(dc, endDeg);
        if (frac < 0.02) {
            drawArcCap(dc, startDeg);
        } else {
            dc.setColor(color, Gfx.COLOR_TRANSPARENT);
            dc.drawArc(centerX, centerY, arcR, Gfx.ARC_CLOCKWISE,
                normDeg(90.0 - startDeg), normDeg(90.0 - fillDeg));
            drawArcCap(dc, startDeg);
            drawArcCap(dc, fillDeg);
        }
        dc.setPenWidth(1);
    }

    // Cappuccio tondo all'estremo di un arco (colore corrente del dc).
    hidden function drawArcCap(dc, deg) {
        var rad = deg * Math.PI / 180.0;
        dc.fillCircle(
            (centerX + arcR * Math.sin(rad)).toNumber(),
            (centerY - arcR * Math.cos(rad)).toNumber(),
            ARC_PEN / 2);
    }

    hidden function ratio(value, goal) {
        if (value == null || goal == null || goal <= 0) { return 0.0; }
        return value.toFloat() / goal.toFloat();
    }

    // ----- Quadranti -----

    // Alto-sinistra: batteria (% e giorni residui stimati).
    hidden function drawBatteryQuadrant(dc, cx, cy, stats) {
        var batt = (stats != null && stats.battery != null) ? stats.battery : 0.0;
        var battInt = batt.toNumber();

        var color = C_BATTERY;
        if (battInt <= 20) { color = Gfx.COLOR_RED; }
        else if (battInt <= 40) { color = Gfx.COLOR_YELLOW; }
        drawGauge(dc, 290, batt / 100.0, color);

        var s = battInt.toString() + "%";
        if (stats != null && (stats has :batteryInDays) && stats.batteryInDays != null) {
            s = s + " " + stats.batteryInDays.format("%.0f") + daysSuffix;
        }
        drawBatteryIcon(dc, cx - TOP_X, cy - TOP_Y + ICON_DY, color, battInt);
        drawValue(dc, cx - TOP_X, cy - TOP_Y + VALUE_DY, s, Gfx.COLOR_WHITE);
    }

    // Alto-destra: passi rispetto all'obiettivo giornaliero.
    hidden function drawStepsQuadrant(dc, cx, cy, am) {
        var steps = 0;
        var goal = 0;
        if (am != null) {
            if (am.steps != null) { steps = am.steps; }
            if (am.stepGoal != null) { goal = am.stepGoal; }
        }
        drawGauge(dc, 20, ratio(steps, goal), C_STEPS);
        drawStepsIcon(dc, cx + TOP_X, cy - TOP_Y + ICON_DY);
        drawValue(dc, cx + TOP_X, cy - TOP_Y + VALUE_DY, groupThousands(steps), Gfx.COLOR_WHITE);
    }

    // Basso-destra: piani saliti rispetto all'obiettivo.
    hidden function drawFloorsQuadrant(dc, cx, cy, am) {
        var floors = 0;
        var goal = 0;
        if (am != null) {
            if ((am has :floorsClimbed) && am.floorsClimbed != null) {
                floors = am.floorsClimbed;
            }
            if ((am has :floorsClimbedGoal) && am.floorsClimbedGoal != null) {
                goal = am.floorsClimbedGoal;
            }
        }
        drawGauge(dc, 110, ratio(floors, goal), C_FLOORS);
        drawStairsIcon(dc, cx + BOT_X, cy + BOT_Y + ICON_DY, 12);
        var s = (goal > 0) ? Lang.format("$1$/$2$", [floors, goal]) : floors.toString();
        drawValue(dc, cx + BOT_X, cy + BOT_Y + VALUE_DY, s, Gfx.COLOR_WHITE);
    }

    // Basso-sinistra: minuti di attività intensa della settimana.
    hidden function drawIntensityQuadrant(dc, cx, cy, am) {
        var mins = 0;
        var goal = 0;
        if (am != null) {
            if ((am has :activeMinutesWeek) && am.activeMinutesWeek != null
                    && am.activeMinutesWeek.total != null) {
                mins = am.activeMinutesWeek.total;
            }
            if ((am has :activeMinutesWeekGoal) && am.activeMinutesWeekGoal != null) {
                goal = am.activeMinutesWeekGoal;
            }
        }
        drawGauge(dc, 200, ratio(mins, goal), C_INTENS);
        drawBoltIcon(dc, cx - BOT_X, cy + BOT_Y + ICON_DY);
        var s = (goal > 0) ? Lang.format("$1$/$2$", [mins, goal]) : mins.toString();
        drawValue(dc, cx - BOT_X, cy + BOT_Y + VALUE_DY, s, Gfx.COLOR_WHITE);
    }

    // ----- Helper testo -----

    hidden function drawValue(dc, x, y, text, color) {
        dc.setColor(color, Gfx.COLOR_TRANSPARENT);
        dc.drawText(x, y, Gfx.FONT_XTINY, text,
            Gfx.TEXT_JUSTIFY_CENTER | Gfx.TEXT_JUSTIFY_VCENTER);
    }

    // 8432 → "8.432" (separatore delle migliaia all'italiana).
    hidden function groupThousands(n) {
        var s = n.toString();
        var out = "";
        var len = s.length();
        for (var i = 0; i < len; i++) {
            if (i > 0 && (len - i) % 3 == 0) { out = out + "."; }
            out = out + s.substring(i, i + 1);
        }
        return out;
    }

    hidden function toUserTemp(t) {
        if (Sys.getDeviceSettings().temperatureUnits == Sys.UNIT_STATUTE) {
            t = (t * 9.0 / 5.0) + 32.0;
        }
        return t.toNumber().toString() + "°";
    }

    // ----- Centro: secondi, orario, data, stato -----

    hidden function drawCenterTime(dc, cx, cy) {
        var clock = Sys.getClockTime();
        var hour = clock.hour;
        if (!Sys.getDeviceSettings().is24Hour) {
            hour = hour % 12;
            if (hour == 0) { hour = 12; }
        }
        var timeStr = Lang.format("$1$:$2$", [
            hour.format("%02d"),
            clock.min.format("%02d")
        ]);

        dc.setColor(Gfx.COLOR_WHITE, Gfx.COLOR_TRANSPARENT);
        dc.drawText(cx, cy - 18, Gfx.FONT_NUMBER_MEDIUM, timeStr,
            Gfx.TEXT_JUSTIFY_CENTER | Gfx.TEXT_JUSTIFY_VCENTER);
    }

    // Secondi sopra l'orario, in arancio. Mostrati esclusivamente quando
    // l'orologio è sveglio (isAwake): in low-power mode onUpdate viene chiamato
    // al più una volta al minuto, quindi i secondi sarebbero un valore fermo e
    // fuorviante → li nascondiamo.
    hidden function drawCenterSeconds(dc, cx, cy) {
        if (!isAwake) { return; }
        var seconds = Sys.getClockTime().sec;
        dc.setColor(C_INTENS, Gfx.COLOR_TRANSPARENT);
        dc.drawText(cx, cy - TOP_Y + VALUE_DY, Gfx.FONT_TINY, seconds.format("%02d"),
            Gfx.TEXT_JUSTIFY_CENTER | Gfx.TEXT_JUSTIFY_VCENTER);
    }

    // Separatore tra ora e data. Da sveglio è una barra di avanzamento dei
    // secondi (arancio con pallino in punta); in low-power resta una linea blu
    // fissa, così nulla sullo schermo finge di essere aggiornato al secondo.
    hidden function drawSecondsBar(dc, cx, y) {
        var half = 50;
        if (!isAwake) {
            dc.setColor(C_SEP, Gfx.COLOR_TRANSPARENT);
            dc.setPenWidth(1);
            dc.drawLine(cx - half, y, cx + half, y);
            return;
        }
        var sec = Sys.getClockTime().sec;
        var fillX = cx - half + (2 * half * sec) / 59;

        dc.setColor(C_TRACK, Gfx.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(cx - half, y - 1, 2 * half, 3, 1);
        dc.setColor(C_INTENS, Gfx.COLOR_TRANSPARENT);
        if (fillX > cx - half) {
            dc.fillRoundedRectangle(cx - half, y - 1, fillX - (cx - half), 3, 1);
        }
        dc.setColor(Gfx.COLOR_WHITE, Gfx.COLOR_TRANSPARENT);
        dc.fillCircle(fillX, y, 3);
    }

    hidden function drawCenterDate(dc, cx, cy) {
        var info = Gregorian.info(Time.now(), Time.FORMAT_SHORT);
        var dateStr = Lang.format("$1$ $2$/$3$", [
            dayNames[info.day_of_week - 1],
            info.day.format("%02d"),
            info.month.format("%02d")
        ]);
        dc.setColor(C_DATE, Gfx.COLOR_TRANSPARENT);
        dc.drawText(cx, cy + 23, Gfx.FONT_TINY, dateStr,
            Gfx.TEXT_JUSTIFY_CENTER | Gfx.TEXT_JUSTIFY_VCENTER);
    }

    // Riga di stato sotto la data: fase lunare e, se connesso, il telefono.
    // Senza telefono la luna resta centrata.
    hidden function drawStatusRow(dc, cx, y) {
        var ds = Sys.getDeviceSettings();
        var connected = (ds has :phoneConnected) ? (ds.phoneConnected == true) : false;
        if (connected) {
            drawMoonPhase(dc, cx - 12, y);
            drawPhoneIcon(dc, cx + 12, y);
        } else {
            drawMoonPhase(dc, cx, y);
        }
    }

    // ----- Campi nei varchi cardinali -----

    hidden function drawFieldHR(dc, x, y) {
        var hr = readHeartRate();
        drawHeartIcon(dc, x, y + ICON_DY, 6);
        drawValue(dc, x, y + VALUE_DY, (hr != null) ? hr.toString() : "--",
            Gfx.COLOR_WHITE);
    }

    hidden function drawFieldAltitude(dc, x, y) {
        var alt = null;
        var info = Activity.getActivityInfo();
        if (info != null && (info has :altitude) && info.altitude != null) {
            alt = info.altitude;
        }
        var altStr = "--";
        if (alt != null) {
            var unit = "m";
            if (Sys.getDeviceSettings().elevationUnits == Sys.UNIT_STATUTE) {
                alt = alt * 3.28084;
                unit = "ft";
            }
            altStr = alt.toNumber().toString() + unit;
        }
        drawMountainIcon(dc, x, y + ICON_DY, 10);
        drawValue(dc, x, y + VALUE_DY, altStr, Gfx.COLOR_WHITE);
    }

    // Meteo in alto: icona della condizione e, sotto, una sola riga
    // "attuale · min/max".
    hidden function drawFieldWeather(dc, x, y) {
        if (!(Toybox has :Weather)) { return; }
        var current = Weather.getCurrentConditions();
        if (current == null) {
            drawValue(dc, x, y + 17, "--°", Gfx.COLOR_WHITE);
            return;
        }

        var s = (current.temperature != null) ? toUserTemp(current.temperature) : "--°";
        if (current.lowTemperature != null && current.highTemperature != null) {
            var lo = toUserTemp(current.lowTemperature);
            var hi = toUserTemp(current.highTemperature);
            s = s + " · " + lo.substring(0, lo.length() - 1) + "/" + hi;
        }

        WeatherIcons.draw(dc, x, y, 18, current.condition);
        drawValue(dc, x, y + 17, s, Gfx.COLOR_WHITE);
    }

    // Alba (prossima) e tramonto in basso, su due righe icona + orario.
    hidden function drawFieldSunTimes(dc, x, y) {
        var riseStr = "--:--";
        var nowVal = Time.now().value();
        if (cachedSunrise != null && cachedSunrise.value() > nowVal) {
            riseStr = formatLocalHM(cachedSunrise);
        } else if (cachedTomorrowSunrise != null) {
            riseStr = formatLocalHM(cachedTomorrowSunrise);
        } else if (cachedSunrise != null) {
            riseStr = formatLocalHM(cachedSunrise);
        }
        var setStr = (cachedSunset != null) ? formatLocalHM(cachedSunset) : "--:--";

        // Blocco [icona 11px][4px][testo] centrato orizzontalmente su x.
        var tw = dc.getTextWidthInPixels(riseStr, Gfx.FONT_XTINY);
        var tw2 = dc.getTextWidthInPixels(setStr, Gfx.FONT_XTINY);
        if (tw2 > tw) { tw = tw2; }
        var left = x - (11 + 4 + tw) / 2;
        var iconX = left + 5;
        var textX = left + 15;

        drawSunHorizonIcon(dc, iconX, y - 1, 11, Gfx.COLOR_YELLOW, true);
        drawSunHorizonIcon(dc, iconX, y + 15, 11, C_INTENS, false);
        dc.setColor(Gfx.COLOR_WHITE, Gfx.COLOR_TRANSPARENT);
        dc.drawText(textX, y, Gfx.FONT_XTINY, riseStr,
            Gfx.TEXT_JUSTIFY_LEFT | Gfx.TEXT_JUSTIFY_VCENTER);
        dc.drawText(textX, y + 16, Gfx.FONT_XTINY, setStr,
            Gfx.TEXT_JUSTIFY_LEFT | Gfx.TEXT_JUSTIFY_VCENTER);
    }

    // ----- Icone vettoriali -----

    hidden function drawHeartIcon(dc, cx, cy, size) {
        dc.setColor(Gfx.COLOR_RED, Gfx.COLOR_TRANSPARENT);
        // Poligono derivato dal path SVG (viewBox 16x16, centrato in 8,8).
        // s mappa così che la mezza-altezza del cuore = size pixel.
        var s = size.toFloat() / 7.0;
        var cxi = cx.toNumber();
        var cyi = cy.toNumber();
        var pts = [
            [cxi,                         cyi + (7.0 * s).toNumber()],  // punta bassa
            [cxi + (7.0 * s).toNumber(),  cyi + (0.5 * s).toNumber()],  // spalla destra
            [cxi + (8.0 * s).toNumber(),  cyi - (2.8 * s).toNumber()],  // estremo destra
            [cxi + (7.5 * s).toNumber(),  cyi - (5.0 * s).toNumber()],  // lobo dx alto
            [cxi + (4.0 * s).toNumber(),  cyi - (7.0 * s).toNumber()],  // cima lobo dx
            [cxi + (1.5 * s).toNumber(),  cyi - (6.5 * s).toNumber()],  // tacca dx
            [cxi,                         cyi - (4.5 * s).toNumber()],  // centro tacca
            [cxi - (1.5 * s).toNumber(),  cyi - (6.5 * s).toNumber()],  // tacca sx
            [cxi - (4.0 * s).toNumber(),  cyi - (7.0 * s).toNumber()],  // cima lobo sx
            [cxi - (7.5 * s).toNumber(),  cyi - (5.0 * s).toNumber()],  // lobo sx alto
            [cxi - (8.0 * s).toNumber(),  cyi - (2.8 * s).toNumber()],  // estremo sinistra
            [cxi - (7.0 * s).toNumber(),  cyi + (0.5 * s).toNumber()]   // spalla sinistra
        ];
        dc.fillPolygon(pts);
    }

    // Due vette grigie (quota).
    hidden function drawMountainIcon(dc, cx, cy, size) {
        var h = size;
        var baseY = cy + h / 2;
        dc.setColor(Gfx.COLOR_LT_GRAY, Gfx.COLOR_TRANSPARENT);
        dc.fillPolygon([
            [cx - h, baseY], [cx - 2, cy - h / 2], [cx + h / 2, baseY]
        ]);
        dc.fillPolygon([
            [cx, baseY], [cx + h / 2 + 1, cy - h / 4], [cx + h + 1, baseY]
        ]);
    }

    // Scaletta di tre gradini (piani saliti).
    hidden function drawStairsIcon(dc, cx, cy, size) {
        dc.setColor(C_FLOORS, Gfx.COLOR_TRANSPARENT);
        var step = size / 3;
        var w = size;
        var top = cy - (3 * step) / 2;
        dc.fillRectangle(cx - w / 2,          top + 2 * step, w,            step - 1);
        dc.fillRectangle(cx - w / 2 + step,   top + step,     w - step,     step - 1);
        dc.fillRectangle(cx - w / 2 + 2*step, top,            w - 2 * step, step - 1);
    }

    // Batteria orizzontale con riempimento proporzionale alla carica.
    hidden function drawBatteryIcon(dc, cx, cy, color, pct) {
        var bw = 16;
        var bh = 9;
        var bx = cx - (bw + 2) / 2;
        var by = cy - bh / 2;
        dc.setColor(color, Gfx.COLOR_TRANSPARENT);
        dc.setPenWidth(1);
        dc.drawRoundedRectangle(bx, by, bw, bh, 2);
        dc.fillRectangle(bx + bw, by + 2, 2, bh - 4);
        var fillW = (bw - 4) * pct / 100;
        if (fillW > 0) {
            dc.fillRectangle(bx + 2, by + 2, fillW, bh - 4);
        }
    }

    // Due impronte sfalsate (passi).
    hidden function drawStepsIcon(dc, cx, cy) {
        dc.setColor(C_STEPS, Gfx.COLOR_TRANSPARENT);
        // impronta sinistra (più alta)
        dc.fillEllipse(cx - 3, cy - 2, 2, 4);
        dc.fillCircle(cx - 3, cy + 4, 1);
        // impronta destra (più bassa)
        dc.fillEllipse(cx + 3, cy, 2, 4);
        dc.fillCircle(cx + 3, cy + 6, 1);
    }

    // Saetta arancio (minuti di attività intensa).
    hidden function drawBoltIcon(dc, cx, cy) {
        dc.setColor(C_INTENS, Gfx.COLOR_TRANSPARENT);
        dc.fillPolygon([
            [cx + 2, cy - 7], [cx - 4, cy + 1], [cx,     cy + 1],
            [cx - 2, cy + 7], [cx + 4, cy - 1], [cx,     cy - 1]
        ]);
    }

    // Icona alba/tramonto: semisole sull'orizzonte con raggi e freccia.
    // up = true → alba (freccia verso l'alto), false → tramonto (freccia in basso).
    hidden function drawSunHorizonIcon(dc, cx, cy, size, color, up) {
        var hw = size / 2;            // mezza larghezza dell'orizzonte
        var hy = cy + 2;              // linea dell'orizzonte
        var r  = (size / 4.0) + 1.0;  // raggio del semisole

        dc.setColor(color, Gfx.COLOR_TRANSPARENT);

        // Cupola del sole: base piatta appoggiata sull'orizzonte
        var degs = [180, 210, 240, 270, 300, 330, 360];
        var dome = new [degs.size()];
        for (var i = 0; i < degs.size(); i++) {
            var a = degs[i] * Math.PI / 180.0;
            dome[i] = [
                (cx + r * Math.cos(a)).toNumber(),
                (hy + r * Math.sin(a)).toNumber()
            ];
        }
        dc.fillPolygon(dome);

        // Raggi rivolti verso l'alto
        dc.setPenWidth(1);
        var rays = [-55, 0, 55];
        for (var i = 0; i < rays.size(); i++) {
            var a = (rays[i] - 90) * Math.PI / 180.0;
            dc.drawLine(
                cx + (r + 1) * Math.cos(a), hy + (r + 1) * Math.sin(a),
                cx + (r + 3) * Math.cos(a), hy + (r + 3) * Math.sin(a));
        }

        // Linea dell'orizzonte
        dc.drawLine(cx - hw, hy, cx + hw, hy);

        // Freccia di direzione sotto l'orizzonte
        var ay = hy + 2;
        if (up) {
            dc.fillPolygon([[cx, ay], [cx - 3, ay + 3], [cx + 3, ay + 3]]);
        } else {
            dc.fillPolygon([[cx, ay + 3], [cx - 3, ay], [cx + 3, ay]]);
        }
    }

    // ----- Helpers HR / Posizione / Sole -----

    hidden function readHeartRate() {
        var actInfo = Activity.getActivityInfo();
        if (actInfo != null && actInfo.currentHeartRate != null) {
            return actInfo.currentHeartRate;
        }
        var iter = ActivityMonitor.getHeartRateHistory(1, true);
        if (iter != null) {
            var sample = iter.next();
            if (sample != null
                    && sample.heartRate != null
                    && sample.heartRate != ActivityMonitor.INVALID_HR_SAMPLE) {
                return sample.heartRate;
            }
        }
        return null;
    }

    // Posizione usata solo per il calcolo astronomico di alba/tramonto.
    // Si tenta, nell'ordine:
    //   1) la località di osservazione del meteo (Toybox.Weather), che segue la
    //      posizione del telefono/orologio (richiede il permesso Positioning);
    //   2) l'ultima posizione nota del GPS (Toybox.Position.getInfo()), che NON
    //      accende il GPS ma restituisce l'ultimo fix disponibile;
    //   3) il valore salvato in Storage da una sessione precedente.
    // La prima posizione valida trovata viene messa in cache in Storage e
    // riutilizzata quando le altre fonti non sono disponibili.
    hidden function getLocation() {
        // 1) Località di osservazione del meteo.
        if (Toybox has :Weather) {
            var current = Weather.getCurrentConditions();
            if (current != null
                    && (current has :observationLocationPosition)
                    && current.observationLocationPosition != null) {
                var loc = degreesIfValid(
                    current.observationLocationPosition.toDegrees());
                if (loc != null) { return loc; }
            }
        }

        // 2) Ultima posizione nota del GPS (nessun consumo: solo l'ultimo fix).
        if (Toybox has :Position) {
            var info = Position.getInfo();
            if (info != null && info.position != null) {
                var loc = degreesIfValid(info.position.toDegrees());
                if (loc != null) { return loc; }
            }
        }

        // 3) Posizione salvata in precedenza.
        var sLat = App.Storage.getValue("lastLat");
        var sLon = App.Storage.getValue("lastLon");
        if (sLat != null && sLon != null) {
            return [sLat, sLon];
        }
        return null;
    }

    // Valida una coppia [lat, lon] in gradi: ritorna [lat, lon] (salvandola in
    // cache) se è una posizione plausibile, altrimenti null. Scarta il valore
    // (0,0) che le API restituiscono quando non hanno ancora un fix valido.
    hidden function degreesIfValid(deg) {
        if (deg == null || deg.size() < 2) { return null; }
        var lat = deg[0];
        var lon = deg[1];
        if (lat == null || lon == null) { return null; }
        if (lat == 0.0 && lon == 0.0) { return null; }
        saveLocation(lat, lon);
        return [lat, lon];
    }

    hidden function saveLocation(lat, lon) {
        App.Storage.setValue("lastLat", lat);
        App.Storage.setValue("lastLon", lon);
    }

    hidden function ensureSunData() {
        var loc = getLocation();
        if (loc != null) {
            updateSunCache(loc[0], loc[1]);
        }
    }

    hidden function updateSunCache(lat, lon) {
        var now = Time.now();
        var info = Gregorian.info(now, Time.FORMAT_SHORT);
        var dayKey = info.year * 10000 + info.month * 100 + info.day;
        if (dayKey != lastSunCalcDay) {
            var res = SunCalc.compute(lat, lon, now);
            cachedSunrise = res.get("sunrise");
            cachedSunset  = res.get("sunset");

            var resTw = SunCalc.computeWithZenith(
                lat, lon, now, SunCalc.ZENITH_CIVIL);
            cachedCivilDawn = resTw.get("sunrise");
            cachedCivilDusk = resTw.get("sunset");

            var tomorrow = now.add(new Time.Duration(86400));
            var resT = SunCalc.compute(lat, lon, tomorrow);
            cachedTomorrowSunrise = resT.get("sunrise");

            lastSunCalcDay = dayKey;
        }
    }

    hidden function formatLocalHM(moment) {
        var info = Gregorian.info(moment, Time.FORMAT_SHORT);
        var is24 = Sys.getDeviceSettings().is24Hour;
        var h = info.hour;
        if (!is24) {
            h = h % 12;
            if (h == 0) { h = 12; }
        }
        return Lang.format("$1$:$2$", [h.format("%02d"), info.min.format("%02d")]);
    }

    // ----- Fase lunare -----

    // Calcola la fase lunare a partire dalla sola data corrente: puro calcolo
    // astronomico, NESSUN sensore, GPS o chiamata di rete. Eseguito UNA SOLA
    // VOLTA AL GIORNO (guardia sul day-key, come ensureSunData): il risultato
    // resta in cache e viene riusato a ogni onUpdate senza ricalcolare.
    //
    // FORMULA: si misura l'"età" della luna come tempo trascorso da un
    // novilunio di riferimento noto, riportato nel mese sinodico medio
    // (~29.53 giorni). La frazione del ciclo (0..1) dà fase e illuminazione.
    hidden function ensureMoonData() {
        var now = Time.now();
        var info = Gregorian.info(now, Time.FORMAT_SHORT);
        var dayKey = info.year * 10000 + info.month * 100 + info.day;
        if (dayKey == lastMoonCalcDay) { return; }

        // Novilunio di riferimento: 6 gennaio 2000, 18:14 UTC (JD ~2451550.1),
        // istante di novilunio comunemente usato come epoca nei calcoli lunari.
        var refNewMoon = Gregorian.moment({
            :year => 2000, :month => 1, :day => 6,
            :hour => 18, :minute => 14, :second => 0
        });

        // Giorni trascorsi dal novilunio di riferimento.
        var elapsedDays = now.subtract(refNewMoon).value() / 86400.0;

        // Frazione del ciclo sinodico corrente: phase in [0, 1).
        //   0   = novilunio, 0.5 = plenilunio.
        var phase = elapsedDays / SYNODIC_MONTH;
        phase = phase - Math.floor(phase);
        if (phase < 0.0) { phase += 1.0; }

        // Frazione illuminata del disco: 0 (novilunio) → 1 (plenilunio) → 0.
        cachedMoonFraction = (1.0 - Math.cos(2.0 * Math.PI * phase)) / 2.0;
        // Crescente nella prima metà del ciclo (limbo illuminato a destra),
        // calante nella seconda metà (limbo a sinistra).
        cachedMoonWaxing = (phase < 0.5);
        // Indice 0..7 delle 8 fasi canoniche (0 = novilunio, 1 = crescente,
        // 2 = primo quarto, 3 = gibbosa crescente, 4 = plenilunio,
        // 5 = gibbosa calante, 6 = ultimo quarto, 7 = calante).
        cachedMoonPhaseIndex = (Math.floor(phase * 8.0 + 0.5)).toNumber() % 8;

        lastMoonCalcDay = dayKey;
    }

    // Disegna il glifo della luna nella fase corrente, vettorialmente con dc:
    // disco in ombra + regione illuminata costruita come un unico poligono
    // delimitato dal limbo circolare e dal terminatore (semi-ellisse). In low
    // power mode resta leggero (nessun calcolo: legge solo la cache).
    //
    // (mx, my) = centro del disco; la posizione è decisa da drawStatusRow.
    hidden function drawMoonPhase(dc, mx, my) {
        var R  = 7;           // raggio del disco lunare

        // Disco in ombra + contorno (sempre visibile, anche al novilunio).
        dc.setColor(Gfx.COLOR_DK_GRAY, Gfx.COLOR_BLACK);
        dc.fillCircle(mx, my, R);
        dc.setColor(Gfx.COLOR_LT_GRAY, Gfx.COLOR_TRANSPARENT);
        dc.setPenWidth(1);
        dc.drawCircle(mx, my, R);

        var f = cachedMoonFraction;
        // k: posizione orizzontale del terminatore relativa al limbo (-1..1).
        //   f=0  → k=1  (terminatore sul limbo: nessuna porzione illuminata)
        //   f=.5 → k=0  (terminatore verticale: mezzo disco illuminato)
        //   f=1  → k=-1 (terminatore sul limbo opposto: disco pieno)
        var k = 1.0 - 2.0 * f;
        var sign = cachedMoonWaxing ? 1.0 : -1.0;   // crescente → lato destro

        // Regione illuminata come poligono unico: si scende lungo il limbo
        // circolare e si risale lungo il terminatore (semi-ellisse di
        // semilarghezza k volte quella del limbo a ciascuna quota).
        var N = 16;
        var pts = new [2 * (N + 1)];
        for (var i = 0; i <= N; i++) {
            // limbo: dall'alto (y=-R) verso il basso (y=+R)
            var y = -R + (2.0 * R) * i / N;
            var d = (R * R) - (y * y);
            if (d < 0.0) { d = 0.0; }
            var xl = Math.sqrt(d);
            pts[i] = [ (mx + sign * xl).toNumber(), (my + y).toNumber() ];
            // terminatore: dal basso (y=+R) verso l'alto (y=-R)
            var yt = R - (2.0 * R) * i / N;
            var dt = (R * R) - (yt * yt);
            if (dt < 0.0) { dt = 0.0; }
            var xlt = Math.sqrt(dt);
            pts[N + 1 + i] = [ (mx + sign * k * xlt).toNumber(),
                               (my + yt).toNumber() ];
        }

        dc.setColor(Gfx.COLOR_LT_GRAY, Gfx.COLOR_TRANSPARENT);
        dc.fillPolygon(pts);
        dc.setPenWidth(1);
    }

    // ----- Icona telefono connesso -----

    // Smartphone vettoriale (nessuna PNG) centrato in (cx, cy). Chiamata da
    // drawStatusRow solo quando il telefono è connesso.
    hidden function drawPhoneIcon(dc, cx, cy) {
        var w = 9;               // larghezza del corpo del telefono
        var h = 15;              // altezza del corpo del telefono
        var x = cx - w / 2;
        var y = cy - h / 2;

        dc.setColor(C_DATE, Gfx.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(x, y, w, h, 2);
        dc.setColor(Gfx.COLOR_BLACK, Gfx.COLOR_TRANSPARENT);
        dc.fillRectangle(x + 2, y + 2, w - 4, h - 5);
    }

}
