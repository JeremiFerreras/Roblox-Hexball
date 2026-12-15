"""Turns the simulator's @@ protocol lines into results and a Markdown report."""
import json

PREFIX = "@@"


def parse(name, log, media, status=0):
    result = {"name": name, "status": status, "checks": [], "metrics": [], "traffic": [], "notes": [], "warnings": [], "errors": [],
              "sounds": [], "shots": [], "videos": [], "plots": [], "api": None, "done": False}
    videos = {}
    with open(log, encoding="utf-8", errors="replace") as stream:
        for line in stream:
            if not line.startswith(PREFIX):
                continue
            kind, _, body = line[2:].partition(" ")
            try:
                data = json.loads(body)
            except ValueError:
                result["errors"].append({"world": "simulator", "message": "unreadable %s line" % kind})
                continue
            if kind == "CHECK":
                result["checks"].append(data)
            elif kind == "METRIC":
                result["metrics"].append(data)
            elif kind == "TRAFFIC":
                result["traffic"].append(data)
            elif kind == "NOTE":
                result["notes"].append(data)
            elif kind == "WARN":
                result["warnings"].append(data)
            elif kind == "ERROR":
                result["errors"].append(data)
            elif kind == "SOUND":
                result["sounds"].append(data)
            elif kind == "API":
                result["api"] = data
            elif kind == "DONE":
                result["done"] = True
                result["virtual"] = data.get("time", 0)
            elif kind == "SERIES" and media:
                result["plots"].append(media.plot(name, data))
            elif kind == "FRAME" and media:
                if data["kind"] == "shot":
                    result["shots"].append(media.shot(data))
                else:
                    key = data["video"]
                    if key not in videos:
                        videos[key] = media.video(name + "-" + key, data["fps"])
                    videos[key].add(data["frame"])
    for video in videos.values():
        path = video.close()
        if path:
            result["videos"].append(path)
        if video.sheet:
            result["videos"].append(video.sheet)
    if media:
        result["fonts"] = media.font_name()
    result["ok"] = (status == 0 and result["done"]\n                    and not any(check["failed"] for check in result["checks"])\n                    and not result["errors"] and not result["warnings"])
    return result


def cell(text):
    return str(text).replace("|", "\\|").replace("\n", " ")


def number(value):
    if isinstance(value, float) and not value.is_integer():
        return "%.3f" % value if abs(value) < 10 else "%.1f" % value
    return "%d" % value


SMOOTH_COLUMNS = ["frames judged", "frozen frames", "jumping frames", "drawing delay p95", "drawn ball error p95",
                  "drawn ball error max"]


def smoothness_rows(results):
    rows = []
    for result in results:
        clients = {}
        for metric in result["metrics"]:
            if metric["group"] != "smoothness":
                continue
            for column in SMOOTH_COLUMNS:
                if metric["name"].endswith(" " + column):
                    clients.setdefault(metric["name"][:-len(column) - 1], {})[column] = metric["value"]
        for client, values in clients.items():
            rows.append([result["name"], cell(client)] +
                        [number(values[c]) if c in values else "" for c in SMOOTH_COLUMNS])
    return rows


def markdown(results):
    lines = ["# Informe de simulación", "",
             "Ejecuta los scripts reales de `src/` (servidor y clientes) en Luau, sobre servicios de Roblox "
             "emulados (`sim/`). No es el motor de Roblox: las capturas son un dibujo aproximado de la interfaz "
             "calculada y los tiempos de CPU no son los de Roblox.", "",
             "| Escenario | Resultado | Comprobaciones | Errores | Tiempo |", "|---|---|---|---|---|"]
    for result in results:
        failed = sum(1 for check in result["checks"] if check["failed"])
        errors = sum(1 for check in result["errors"])
        lines.append("| %s | %s | %d bien, %d mal | %d | %.0f s |" % (
            result["name"], "✅" if result["ok"] else "❌", len(result["checks"]) - failed, failed, errors,
            result.get("wall", 0)))
    findings = []
    for result in results:
        for note in result["notes"]:
            text = note["detail"]
            if note["kind"] == "zero-size":
                text = "Elemento visible sin tamaño: " + text.split(": ", 1)[-1]
            if (note["kind"], text) not in findings:
                findings.append((note["kind"], text))
    if findings:
        lines += ["", "## Hallazgos para revisar (no hacen fallar la ejecución)", ""]
        lines += ["- `%s` %s" % (kind, text) for kind, text in findings]
    smooth = smoothness_rows(results)
    if smooth:
        lines += ["", "## Fluidez dibujada por cliente", "",
                  "| Escenario | Cliente | Fotogramas | Congelados % | Saltos % | Retraso p95 ms | Error balón p95 | "
                  "Error balón máx |", "|---|---|---|---|---|---|---|---|"]
        lines += ["| %s |" % " | ".join(row) for row in smooth]
    for result in results:
        lines += ["", "## %s" % result["name"], "", "Tiempo simulado: %.1f s · real: %.1f s · reproducir: "
                  "`python3 sim/run.py %s`" % (result.get("virtual", 0), result.get("wall", 0), result["name"]), ""]
        if result.get("crash"):
            lines += ["**La ejecución no terminó** (estado %s)" % result["status"], "", "```", result["crash"], "```", ""]
        lines += ["| Comprobación | | Veces | Detalle |", "|---|---|---|---|"]
        for check in result["checks"]:
            bad = check["failed"] > 0
            lines.append("| %s | %s | %d | %s |" % (cell(check["name"]), "❌" if bad else "✅",
                                                    check["passed"] + check["failed"],
                                                    cell(check["detail"][:600]) if bad else ""))
        for title, items in (("Errores de script", result["errors"]), ("Avisos del juego", result["warnings"])):
            if items:
                lines += ["", "### " + title, ""]
                lines += ["- `%s` %s" % (item["world"], cell(item["message"][:800])) for item in items[:20]]
        if result["metrics"]:
            lines += ["", "<details><summary>Medidas</summary>", "", "| Grupo | Medida | Valor |", "|---|---|---|"]
            lines += ["| %s | %s | %s %s |" % (m["group"], cell(m["name"]), number(m["value"]), m["unit"])
                      for m in result["metrics"]]
            lines += ["", "</details>"]
        if result["traffic"]:
            lines += ["", "<details><summary>Tráfico de red por remoto</summary>", "",
                      "| Jugador | Sentido | Remoto | Mensajes/s | Bytes/s | Mayor | Perdidos |",
                      "|---|---|---|---|---|---|---|"]
            for t in sorted(result["traffic"], key=lambda t: (t["client"], t["direction"], t["remote"])):
                lines.append("| %s | %s | %s | %.1f | %.0f | %d | %d |" % (
                    t["client"], "↓" if t["direction"] == "down" else "↑", t["remote"], t["messages"] / t["seconds"],
                    t["bytes"] / t["seconds"], t["largest"], t["dropped"]))
            lines += ["", "Los bytes son una estimación del contenido, sin la sobrecarga del protocolo de Roblox.",
                      "", "</details>"]
        if result["sounds"]:
            totals = {}
            for sound in result["sounds"]:
                totals[sound["sound"]] = totals.get(sound["sound"], 0) + sound["plays"]
            lines += ["", "Sonidos reproducidos (todos los clientes): " +
                      ", ".join("%s ×%d" % item for item in sorted(totals.items()))]
        media = result["shots"] + result["videos"] + result["plots"]
        if media:
            lines += ["", "Capturas, videos y gráficas: " + ", ".join("`%s`" % path for path in media)]
    return "\n".join(lines) + "\n"
