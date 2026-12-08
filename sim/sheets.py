"""The report as CSV tables, ready to import in Google Sheets or Excel."""
import csv


def safe(value):
    # Text from the game must never be read as a formula by a spreadsheet.
    if isinstance(value, str) and value[:1] in ("=", "+", "-", "@"):
        return "'" + value
    return value


def write(out, name, header, rows):
    # utf-8-sig so accents survive a double click in Excel.
    with open(out / name, "w", encoding="utf-8-sig", newline="") as stream:
        table = csv.writer(stream)
        table.writerow(header)
        table.writerows([safe(value) for value in row] for row in rows)


def export(results, out):
    write(out, "resumen.csv",
          ["escenario", "resultado", "comprobaciones", "fallidas", "errores", "avisos", "segundos_simulados",
           "segundos_reales"],
          [[r["name"], "ok" if r["ok"] else "FALLA", len(r["checks"]), sum(1 for c in r["checks"] if c["failed"]),
            len(r["errors"]), len(r["warnings"]), round(r.get("virtual", 0), 1), round(r.get("wall", 0), 1)]
           for r in results])
    write(out, "comprobaciones.csv", ["escenario", "comprobacion", "veces_bien", "veces_mal", "detalle"],
          [[r["name"], c["name"], c["passed"], c["failed"], c["detail"]] for r in results for c in r["checks"]])
    write(out, "medidas.csv", ["escenario", "grupo", "medida", "valor", "unidad"],
          [[r["name"], m["group"], m["name"], m["value"], m["unit"]] for r in results for m in r["metrics"]])
    write(out, "trafico.csv",
          ["escenario", "jugador", "sentido", "remoto", "mensajes_por_s", "bytes_por_s", "mayor", "perdidos"],
          [[r["name"], t["client"], t["direction"], t["remote"], round(t["messages"] / t["seconds"], 2),
            round(t["bytes"] / t["seconds"]), t["largest"], t["dropped"]] for r in results for t in r["traffic"]])
