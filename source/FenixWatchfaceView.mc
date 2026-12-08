using Toybox.WatchUi as Ui;
using Toybox.Graphics as Gfx;
using Toybox.System as Sys;
using Toybox.Lang;
using Toybox.Math;
using Toybox.Time;
using Toybox.Time.Gregorian;
using Toybox.ActivityMonitor;
using Toybox.Activity;
using Toybox.Weather;

// Layout "Croce": anello esterno 24h delle fasi del giorno, quattro archi di
// progresso (batteria, passi, piani, minuti intensi) separati da quattro varchi
// sui punti cardinali che ospitano meteo (alto), FC (destra), quota (sinistra)
// e alba/tramonto (basso). Al centro secondi, ora, data, luna e telefono.
// Le posizioni stanno in Layout, i colori in Palette.
class FenixWatchfaceView extends Ui.WatchFace {

    // Stato di alimentazione: true quando l'orologio è "sveglio" e onUpdate
    // viene chiamato ogni secondo (high-power mode); false in low-power mode,
    // quando onUpdate è chiamato al più una volta al minuto. I secondi vengono
    // mostrati solo quando isAwake è true, cioè quando sono effettivamente
    // aggiornati in tempo reale.
    hidden var isAwake = true;

    // Dati semi-statici, ricalcolati al più una volta al giorno.
    hidden var sun;          // alba/tramonto e anello 24h
    hidden var moonLeft;     // glifo lunare accanto al telefono
    hidden var moonCenter;   // glifo lunare centrato (telefono non connesso)

    // Cache della stringa di data: cambia una volta al giorno.
    hidden var lastDateDay = -1;
    hidden var cachedDateStr = "";

    // Formato orario corrente (12/24h): se l'utente lo cambia dalle impostazioni
    // le stringhe già formattate in cache vanno rigenerate.
    hidden var lastIs24 = null;

    // Geometria dello schermo, calcolata una sola volta in onLayout
    hidden var centerX = 0;
    hidden var centerY = 0;
    hidden var ringRadius = 0;
    hidden var arcRadius = 0;

    // Geometria precalcolata in onLayout: icone e cappucci fissi degli archi
    // non richiedono trigonometria a ogni frame.
    hidden var iconHeart = null;
    hidden var iconMountain = null;
    hidden var iconSunrise = null;
    hidden var iconSunset = null;
    hidden var iconBolt = null;
    hidden var sunTextX = 0;          // ascissa (sinistra) degli orari alba/tramonto
    hidden var capCache = null;       // gradi → [x, y] per gli estremi fissi degli archi

    // Snapshot dei dati di sistema del frame corrente, letto una volta sola in
    // onUpdate e usato dai singoli campi.
    hidden var frameSettings = null;
    hidden var frameActMon = null;
    hidden var frameActivity = null;
    hidden var frameStats = null;
    hidden var frameWeather = null;
    hidden var frameNow = null;

    // Stringhe localizzate, caricate una volta sola da resources/strings.
    hidden var dayNames = null;
    hidden var strNoTime = "--:--";
    hidden var strNoValue = "--";
    hidden var strMeters = "m";
    hidden var strFeet = "ft";
    hidden var strPercent = "%";
    hidden var strDegree = "°";
    hidden var strDays = "g";

    function initialize() {
        WatchFace.initialize();
        sun = new SunData();
    }

    // onLayout: eseguito una sola volta. Calcola la geometria, precalcola le
    // icone e carica le stringhe localizzate.
    function onLayout(dc) {
        centerX = dc.getWidth() / 2;
        centerY = dc.getHeight() / 2;
        ringRadius = centerX - Layout.RING_INSET;
        arcRadius  = centerX - Layout.ARC_INSET;

        loadStrings();
        buildIcons(dc);
        buildArcCaps();

        var moonY = centerY + Layout.STATUS_DY;
        moonLeft   = new MoonPhase(centerX - Layout.STATUS_DX, moonY, Layout.MOON_R);
        moonCenter = new MoonPhase(centerX, moonY, Layout.MOON_R);
    }

    // Geometria delle icone vettoriali, nella loro posizione definitiva.
    hidden function buildIcons(dc) {
        var cx = centerX;
        var cy = centerY;
        iconHeart    = Icons.buildHeart(cx + Layout.SIDE_X, cy + Layout.ICON_DY, 6);
        iconMountain = Icons.buildMountain(cx - Layout.SIDE_X, cy + Layout.ICON_DY, 12);
        iconBolt     = Icons.buildBolt(cx - Layout.BOT_X,
            cy + Layout.BOT_Y + Layout.ICON_DY, 8);

        // Blocco alba/tramonto [icona][4px][orario] centrato orizzontalmente,
        // con la larghezza di un orario di riferimento ("00:00").
        var tw = dc.getTextWidthInPixels("00:00", Gfx.FONT_XTINY);
        var left = cx - (Layout.SUN_ICON + 4 + tw) / 2;
        var iconX = left + Layout.SUN_ICON / 2;
        sunTextX = left + Layout.SUN_ICON + 4;
        var sy = cy + Layout.SUN_DY;
        iconSunrise = Icons.buildSunHorizon(iconX, sy - 1, Layout.SUN_ICON, true);
        iconSunset  = Icons.buildSunHorizon(iconX, sy + Layout.SUN_ROW_H - 1,
            Layout.SUN_ICON, false);
    }

    // Estremi fissi dei quattro archi (inizio e fine), così a ogni frame si
    // calcola solo la punta del riempimento.
    hidden function buildArcCaps() {
        var starts = [Layout.ARC_BATTERY_DEG, Layout.ARC_STEPS_DEG,
                      Layout.ARC_FLOORS_DEG, Layout.ARC_INTENSITY_DEG];
        capCache = {};
        for (var i = 0; i < starts.size(); i++) {
            capCache.put(starts[i], arcPoint(starts[i]));
            capCache.put(starts[i] + Layout.ARC_SPAN, arcPoint(starts[i] + Layout.ARC_SPAN));
        }
    }

    // Le stringhe visibili all'utente stanno in resources/strings/strings.xml:
    // si caricano una volta sola in onLayout, mai in onUpdate.
    hidden function loadStrings() {
        dayNames = [
            Ui.loadResource(Rez.Strings.DaySun),
            Ui.loadResource(Rez.Strings.DayMon),
            Ui.loadResource(Rez.Strings.DayTue),
            Ui.loadResource(Rez.Strings.DayWed),
            Ui.loadResource(Rez.Strings.DayThu),
            Ui.loadResource(Rez.Strings.DayFri),
            Ui.loadResource(Rez.Strings.DaySat)
        ];
        strNoTime  = Ui.loadResource(Rez.Strings.NoData);
        strNoValue = Ui.loadResource(Rez.Strings.NoValue);
        strMeters  = Ui.loadResource(Rez.Strings.UnitMeters);
        strFeet    = Ui.loadResource(Rez.Strings.UnitFeet);
        strPercent = Ui.loadResource(Rez.Strings.UnitPercent);
        strDegree  = Ui.loadResource(Rez.Strings.UnitDegree);
        strDays    = Ui.loadResource(Rez.Strings.UnitDays);
    }

    // onShow: la watchface torna visibile → invalidiamo la cache del sole così
    // che al primo update venga rigenerata (i dati potrebbero essere cambiati).
    function onShow() {
        sun.invalidate();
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

        // Snapshot dei dati di sistema: ogni chiamata a queste API ha un costo
        // non trascurabile, quindi si legge UNA sola volta per frame e la
        // usano tutti i campi.
        frameSettings = Sys.getDeviceSettings();
        frameActMon   = ActivityMonitor.getInfo();
        frameActivity = Activity.getActivityInfo();
        frameStats    = Sys.getSystemStats();
        frameWeather  = readWeather();
        var clock = Sys.getClockTime();

        // Un solo Gregorian.info per frame: la chiave di giornata serve a sole,
        // luna e stringa della data.
        frameNow = Time.now();
        var dateInfo = Gregorian.info(frameNow, Time.FORMAT_SHORT);
        var dayKey   = dateInfo.year * 10000 + dateInfo.month * 100 + dateInfo.day;

        // Cambio 12/24h dalle impostazioni: invalida le stringhe orarie in cache.
        var is24 = frameSettings.is24Hour;
        if (lastIs24 != is24) {
            lastIs24 = is24;
            sun.refreshStrings(is24);
        }

        // Dati semi-statici, ricalcolati solo al cambio giorno.
        sun.ensure(dayKey, frameNow, frameWeather, is24, clock);
        moonLeft.update(dayKey, frameNow, sun.isSouthern());
        moonCenter.update(dayKey, frameNow, sun.isSouthern());
        ensureDateString(dayKey, dateInfo);

        // Antialiasing di archi, poligoni e linee oblique (CIQ >= 3.2). Il
        // display MIP del Fenix 6 Pro non supporta l'alpha blending, quindi
        // l'effetto può essere minimo: la chiamata è comunque innocua.
        if (dc has :setAntiAlias) {
            dc.setAntiAlias(true);
        }

        // Layer 0: sfondo + anello 24h + ora corrente
        dc.setColor(Gfx.COLOR_BLACK, Gfx.COLOR_BLACK);
        dc.clear();
        drawPhaseRing(dc, cx, cy);
        drawNowIndicator(dc, cx, cy, ringRadius, clock);

        // Layer 1: quadranti (arco di progresso + icona + valore)
        drawBatteryQuadrant(dc, cx, cy);
        drawStepsQuadrant(dc, cx, cy);
        drawFloorsQuadrant(dc, cx, cy);
        drawIntensityQuadrant(dc, cx, cy);

        // Layer 2: varchi cardinali
        drawFieldWeather(dc, cx, cy);
        drawFieldHR(dc, cx + Layout.SIDE_X, cy);
        drawFieldAltitude(dc, cx - Layout.SIDE_X, cy);
        drawFieldSunTimes(dc, cy);

        // Layer 3: colonna centrale
        drawCenterSeconds(dc, cx, cy, clock);
        drawCenterTime(dc, cx, cy, clock, is24);
        drawSecondsBar(dc, cx, cy + Layout.BAR_DY, clock);
        drawCenterDate(dc, cx, cy);
        drawStatusRow(dc, cx, cy);
    }

    // Condizioni meteo lette una sola volta per frame.
    hidden function readWeather() {
        if (!(Toybox has :Weather)) { return null; }
        return Weather.getCurrentConditions();
    }

    // ----- Anello 24h delle fasi del giorno (cerchio esterno) -----

    hidden function drawPhaseRing(dc, cx, cy) {
        dc.setPenWidth(Layout.RING_PEN);
        var arcs = sun.getPhaseArcs();
        if (arcs == null) {
            // Nessun dato di posizione: anello neutro monocromatico.
            dc.setColor(Palette.RING_NIGHT, Gfx.COLOR_TRANSPARENT);
            dc.drawCircle(cx, cy, ringRadius);
        } else {
            for (var i = 0; i < arcs.size(); i++) {
                var arc = arcs[i];
                dc.setColor(arc[2], Gfx.COLOR_TRANSPARENT);
                dc.drawArc(cx, cy, ringRadius, Gfx.ARC_CLOCKWISE, arc[0], arc[1]);
            }
        }
        dc.setPenWidth(1);
    }

    hidden function drawNowIndicator(dc, cx, cy, radius, clock) {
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

    // ----- Archi di progresso -----

    // Punto dell'arco di progresso all'angolo deg (gradi orari, 0 = ore 12).
    hidden function arcPoint(deg) {
        var rad = deg * Math.PI / 180.0;
        return [
            (centerX + arcRadius * Math.sin(rad) + 0.5).toNumber(),
            (centerY - arcRadius * Math.cos(rad) + 0.5).toNumber()
        ];
    }

    // Converte gradi orari (0 = ore 12, senso orario) nei gradi di drawArc
    // (0 = ore 3, senso antiorario), normalizzati in [0, 360).
    hidden function toArcDeg(deg) {
        var d = 90 - deg;
        while (d < 0)    { d += 360; }
        while (d >= 360) { d -= 360; }
        return d;
    }

    hidden function drawCap(dc, pt) {
        dc.fillCircle(pt[0], pt[1], Layout.ARC_PEN / 2);
    }

    // Arco di progresso con estremi arrotondati: binario grigio per tutta
    // l'ampiezza e riempimento colorato in senso orario da startDeg.
    // frac viene limitato a [0, 1].
    hidden function drawGauge(dc, startDeg, frac, color) {
        if (frac < 0.0) { frac = 0.0; }
        if (frac > 1.0) { frac = 1.0; }
        var endDeg = startDeg + Layout.ARC_SPAN;

        dc.setPenWidth(Layout.ARC_PEN);
        dc.setColor(Palette.ARC_TRACK, Gfx.COLOR_TRANSPARENT);
        dc.drawArc(centerX, centerY, arcRadius, Gfx.ARC_CLOCKWISE,
            toArcDeg(startDeg), toArcDeg(endDeg));
        drawCap(dc, capCache[endDeg]);

        // Sotto 1° di riempimento drawArc disegnerebbe un cerchio intero.
        var fillDeg = startDeg + Layout.ARC_SPAN * frac;
        if (fillDeg - startDeg < 1.0) {
            drawCap(dc, capCache[startDeg]);
        } else {
            dc.setColor(color, Gfx.COLOR_TRANSPARENT);
            dc.drawArc(centerX, centerY, arcRadius, Gfx.ARC_CLOCKWISE,
                toArcDeg(startDeg), toArcDeg(fillDeg.toNumber()));
            drawCap(dc, capCache[startDeg]);
            drawCap(dc, (frac >= 1.0) ? capCache[endDeg] : arcPoint(fillDeg));
        }
        dc.setPenWidth(1);
    }

    hidden function ratio(value, goal) {
        if (goal <= 0) { return 0.0; }
        return value.toFloat() / goal.toFloat();
    }

    // ----- Quadranti -----

    // Alto-sinistra: batteria, percentuale e giorni di autonomia stimati
    // (es. "78% 9g"). Arco e icona seguono il colore della carica.
    hidden function drawBatteryQuadrant(dc, cx, cy) {
        var stats = frameStats;
        var batt = (stats != null && stats.battery != null) ? stats.battery : 0.0;
        var battInt = batt.toNumber();
        var color = batteryColor(battInt);
        drawGauge(dc, Layout.ARC_BATTERY_DEG, batt / 100.0,
            (battInt > 40) ? Palette.ARC_BATTERY : color);

        var s = battInt.toString() + strPercent;
        if (stats != null && (stats has :batteryInDays) && stats.batteryInDays != null) {
            s = s + " " + stats.batteryInDays.format("%.0f") + strDays;
        }
        var x = cx - Layout.TOP_X;
        Icons.drawBattery(dc, x, cy - Layout.TOP_Y + Layout.ICON_DY, battInt, color);
        drawValue(dc, x, cy - Layout.TOP_Y + Layout.VALUE_DY, s, Gfx.COLOR_WHITE);
    }

    hidden function batteryColor(pct) {
        if (pct <= 20) { return Gfx.COLOR_RED; }
        if (pct <= 40) { return Gfx.COLOR_YELLOW; }
        return Gfx.COLOR_GREEN;
    }

    // Alto-destra: passi rispetto all'obiettivo giornaliero.
    hidden function drawStepsQuadrant(dc, cx, cy) {
        var info = frameActMon;
        var steps = 0;
        var goal = 0;
        if (info != null) {
            if (info.steps != null) { steps = info.steps; }
            if (info.stepGoal != null) { goal = info.stepGoal; }
        }
        drawGauge(dc, Layout.ARC_STEPS_DEG, ratio(steps, goal), Palette.ARC_STEPS);

        var x = cx + Layout.TOP_X;
        Icons.drawFootprints(dc, x, cy - Layout.TOP_Y + Layout.ICON_DY, Palette.ARC_STEPS);
        drawValue(dc, x, cy - Layout.TOP_Y + Layout.VALUE_DY,
            groupThousands(steps), goalColor(steps, goal));
    }

    // Basso-destra: piani saliti rispetto all'obiettivo.
    hidden function drawFloorsQuadrant(dc, cx, cy) {
        var info = frameActMon;
        var floors = 0;
        var goal = 0;
        if (info != null) {
            if ((info has :floorsClimbed) && info.floorsClimbed != null) {
                floors = info.floorsClimbed;
            }
            if ((info has :floorsClimbedGoal) && info.floorsClimbedGoal != null) {
                goal = info.floorsClimbedGoal;
            }
        }
        drawGauge(dc, Layout.ARC_FLOORS_DEG, ratio(floors, goal), Palette.ARC_FLOORS);

        var x = cx + Layout.BOT_X;
        Icons.drawStairs(dc, x, cy + Layout.BOT_Y + Layout.ICON_DY, 12, Palette.ARC_FLOORS);
        var s = (goal > 0) ? Lang.format("$1$/$2$", [floors, goal]) : floors.toString();
        drawValue(dc, x, cy + Layout.BOT_Y + Layout.VALUE_DY, s, goalColor(floors, goal));
    }

    // Basso-sinistra: minuti di attività intensa della settimana, come in
    // Garmin Connect (ActiveMinutes.total = moderati + 2 x vigorosi).
    hidden function drawIntensityQuadrant(dc, cx, cy) {
        var info = frameActMon;
        var minutes = 0;
        var goal = 0;
        if (info != null) {
            if ((info has :activeMinutesWeek) && info.activeMinutesWeek != null
                    && info.activeMinutesWeek.total != null) {
                minutes = info.activeMinutesWeek.total;
            }
            if ((info has :activeMinutesWeekGoal) && info.activeMinutesWeekGoal != null) {
                goal = info.activeMinutesWeekGoal;
            }
        }
        drawGauge(dc, Layout.ARC_INTENSITY_DEG, ratio(minutes, goal), Palette.ARC_INTENSITY);

        Icons.drawBolt(dc, iconBolt);
        var s = (goal > 0) ? Lang.format("$1$/$2$", [minutes, goal]) : minutes.toString();
        drawValue(dc, cx - Layout.BOT_X, cy + Layout.BOT_Y + Layout.VALUE_DY, s,
            goalColor(minutes, goal));
    }

    // Obiettivo raggiunto → valore in verde (feedback immediato a colpo d'occhio).
    hidden function goalColor(value, goal) {
        return (goal > 0 && value >= goal) ? Palette.GOAL : Gfx.COLOR_WHITE;
    }

    // ----- Varchi cardinali -----

    // Alto: icona meteo e una sola riga "attuale · min/max". Se la riga è
    // troppo larga per il varco si usa la forma corta "attuale min/max".
    hidden function drawFieldWeather(dc, cx, cy) {
        var weather = frameWeather;
        var y = cy + Layout.WEATHER_DY;
        var textY = y + Layout.WEATHER_TEXT_DY;
        if (weather == null) {
            drawValue(dc, cx, textY, strNoValue + strDegree, Gfx.COLOR_WHITE);
            return;
        }

        var cur = (weather.temperature != null)
            ? toDisplayTemp(weather.temperature) : strNoValue;
        var full = cur + strDegree;
        var short = full;
        if (weather.lowTemperature != null && weather.highTemperature != null) {
            var lo = toDisplayTemp(weather.lowTemperature);
            var hi = toDisplayTemp(weather.highTemperature);
            full  = full + " · " + lo + strDegree + "/" + hi + strDegree;
            short = short + " " + lo + "/" + hi;
        }
        var text = (dc.getTextWidthInPixels(full, Gfx.FONT_XTINY) > Layout.WEATHER_MAX_W)
            ? short : full;

        WeatherIcons.draw(dc, cx, y, 18, weather.condition);
        drawValue(dc, cx, textY, text, Gfx.COLOR_WHITE);
    }

    // Converte una temperatura in °C nell'unità impostata sull'orologio.
    hidden function toDisplayTemp(celsius) {
        var t = celsius;
        if (frameSettings.temperatureUnits == Sys.UNIT_STATUTE) {
            t = (t * 9.0 / 5.0) + 32.0;
        }
        return t.toNumber().toString();
    }

    // Destra: frequenza cardiaca.
    hidden function drawFieldHR(dc, x, cy) {
        var hr = readHeartRate(frameActivity);
        Icons.drawHeart(dc, iconHeart);
        drawValue(dc, x, cy + Layout.VALUE_DY,
            (hr != null) ? hr.toString() : strNoValue, Gfx.COLOR_WHITE);
    }

    // Sinistra: quota barometrica in m o ft.
    hidden function drawFieldAltitude(dc, x, cy) {
        var info = frameActivity;
        Icons.drawMountain(dc, iconMountain);
        var s = strNoValue;
        if (info != null && (info has :altitude) && info.altitude != null) {
            var alt = info.altitude;
            var unit = strMeters;
            if (frameSettings.elevationUnits == Sys.UNIT_STATUTE) {
                alt = alt * 3.28084;
                unit = strFeet;
            }
            s = alt.toNumber().toString() + unit;
        }
        drawValue(dc, x, cy + Layout.VALUE_DY, s, Gfx.COLOR_WHITE);
    }

    // Basso: prossima alba e tramonto, su due righe icona + orario.
    hidden function drawFieldSunTimes(dc, cy) {
        var rise = sun.getNextSunriseStr(frameNow);
        var set  = sun.getSunsetStr();
        var y = cy + Layout.SUN_DY;

        Icons.drawSunHorizon(dc, iconSunrise, Gfx.COLOR_YELLOW);
        Icons.drawSunHorizon(dc, iconSunset, Palette.SECONDS);
        dc.setColor(Gfx.COLOR_WHITE, Gfx.COLOR_TRANSPARENT);
        dc.drawText(sunTextX, y, Gfx.FONT_XTINY, (rise != null) ? rise : strNoTime,
            Gfx.TEXT_JUSTIFY_LEFT | Gfx.TEXT_JUSTIFY_VCENTER);
        dc.drawText(sunTextX, y + Layout.SUN_ROW_H, Gfx.FONT_XTINY,
            (set != null) ? set : strNoTime,
            Gfx.TEXT_JUSTIFY_LEFT | Gfx.TEXT_JUSTIFY_VCENTER);
    }

    // ----- Colonna centrale -----

    // Secondi sopra l'orario, in arancio. Mostrati esclusivamente quando
    // l'orologio è sveglio (isAwake): in low-power mode onUpdate viene chiamato
    // al più una volta al minuto, quindi i secondi sarebbero un valore fermo e
    // fuorviante → li nascondiamo.
    hidden function drawCenterSeconds(dc, cx, cy, clock) {
        if (!isAwake) { return; }
        dc.setColor(Palette.SECONDS, Gfx.COLOR_TRANSPARENT);
        dc.drawText(cx, cy + Layout.SECONDS_DY, Gfx.FONT_TINY, clock.sec.format("%02d"),
            Gfx.TEXT_JUSTIFY_CENTER | Gfx.TEXT_JUSTIFY_VCENTER);
    }

    hidden function drawCenterTime(dc, cx, cy, clock, is24) {
        var timeStr = Lang.format("$1$:$2$", [
            TimeFormat.displayHour(clock.hour, is24).format("%02d"),
            clock.min.format("%02d")
        ]);
        dc.setColor(Gfx.COLOR_WHITE, Gfx.COLOR_TRANSPARENT);
        dc.drawText(cx, cy + Layout.TIME_DY, Gfx.FONT_NUMBER_MEDIUM, timeStr,
            Gfx.TEXT_JUSTIFY_CENTER | Gfx.TEXT_JUSTIFY_VCENTER);
    }

    // Separatore tra ora e data. Da sveglio è una barra di avanzamento dei
    // secondi (arancio con pallino in punta); in low-power resta una linea blu
    // fissa, così nulla sullo schermo finge di essere aggiornato al secondo.
    hidden function drawSecondsBar(dc, cx, y, clock) {
        var half = Layout.BAR_HALF_W;
        if (!isAwake) {
            dc.setColor(Palette.SEPARATOR, Gfx.COLOR_TRANSPARENT);
            dc.setPenWidth(1);
            dc.drawLine(cx - half, y, cx + half, y);
            return;
        }
        var left = cx - half;
        var fillX = left + (2 * half * clock.sec) / 59;

        dc.setColor(Palette.ARC_TRACK, Gfx.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(left, y - 1, 2 * half, 3, 1);
        if (fillX > left) {
            dc.setColor(Palette.SECONDS, Gfx.COLOR_TRANSPARENT);
            dc.fillRoundedRectangle(left, y - 1, fillX - left, 3, 1);
        }
        dc.setColor(Gfx.COLOR_WHITE, Gfx.COLOR_TRANSPARENT);
        dc.fillCircle(fillX, y, 3);
    }

    // La stringa della data cambia una volta al giorno: viene rigenerata solo
    // al cambio giorno invece che a ogni frame.
    hidden function ensureDateString(dayKey, info) {
        if (dayKey == lastDateDay) { return; }
        cachedDateStr = Lang.format("$1$ $2$/$3$", [
            dayNames[info.day_of_week - 1],
            info.day.format("%02d"),
            info.month.format("%02d")
        ]);
        lastDateDay = dayKey;
    }

    hidden function drawCenterDate(dc, cx, cy) {
        dc.setColor(Palette.ACCENT_LIGHT, Gfx.COLOR_TRANSPARENT);
        dc.drawText(cx, cy + Layout.DATE_DY, Gfx.FONT_TINY, cachedDateStr,
            Gfx.TEXT_JUSTIFY_CENTER | Gfx.TEXT_JUSTIFY_VCENTER);
    }

    // Riga di stato sotto la data: luna e, se connesso, il telefono accanto.
    // Senza telefono la luna resta centrata.
    hidden function drawStatusRow(dc, cx, cy) {
        var connected = (frameSettings has :phoneConnected)
            ? (frameSettings.phoneConnected == true) : false;
        if (!connected) {
            moonCenter.draw(dc);
            return;
        }
        moonLeft.draw(dc);
        Icons.drawPhone(dc, cx + Layout.STATUS_DX, cy + Layout.STATUS_DY,
            Layout.PHONE_W, Layout.PHONE_H, Palette.ACCENT_LIGHT);
    }

    // ----- Helper -----

    hidden function drawValue(dc, x, y, text, color) {
        dc.setColor(color, Gfx.COLOR_TRANSPARENT);
        dc.drawText(x, y, Gfx.FONT_XTINY, text,
            Gfx.TEXT_JUSTIFY_CENTER | Gfx.TEXT_JUSTIFY_VCENTER);
    }

    // 8432 → "8.432" (separatore delle migliaia all'italiana).
    hidden function groupThousands(n) {
        var s = n.toString();
        var len = s.length();
        if (len <= 3) { return s; }
        var out = "";
        for (var i = 0; i < len; i++) {
            if (i > 0 && (len - i) % 3 == 0) { out = out + "."; }
            out = out + s.substring(i, i + 1);
        }
        return out;
    }

    // Frequenza cardiaca: valore corrente, con fallback all'ultimo campione
    // dello storico.
    hidden function readHeartRate(actInfo) {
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
}
