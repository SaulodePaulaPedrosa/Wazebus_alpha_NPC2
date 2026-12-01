#!/usr/bin/env python3
"""
Gera, a partir do OpenStreetMap (Overpass API), os arquivos usados pelo WazeBus:

  - terminais_osm.csv   -> candidatos a terminais/estações (revise antes de usar)
  - itinerarios.csv     -> trajeto das linhas (mesmo formato do seu itinerarios.csv)

Uso (no seu PC, com internet):
    pip install requests
    python gerar_dados_osm.py

Depois copie o conteúdo para assets/dados de transporte/.
Os dados do OSM são voluntários: confira o resultado no mapa e corrija o que for preciso.
Licença dos dados: ODbL (© OpenStreetMap contributors).
"""
import csv
import math
import requests

OVERPASS = "https://overpass-api.de/api/interpreter"
AREA = 'area["name"="Manaus"]["boundary"="administrative"]->.a;'


def overpass(query: str) -> dict:
    r = requests.post(OVERPASS, data={"data": query}, timeout=180,
                      headers={"User-Agent": "WazeBus/1.0 (projeto extensionista)"})
    r.raise_for_status()
    return r.json()


def dist(a, b):
    return math.hypot(a[0] - b[0], a[1] - b[1])


def costurar_vias(vias):
    """Junta os segmentos (ways) da relação em uma única linha contínua."""
    linha = []
    for seg in vias:
        pts = [(p["lat"], p["lon"]) for p in seg]
        if not pts:
            continue
        if linha and dist(linha[-1], pts[-1]) < dist(linha[-1], pts[0]):
            pts.reverse()  # segmento veio no sentido contrário
        linha.extend(pts)
    # remove pontos repetidos seguidos
    limpo = [p for i, p in enumerate(linha) if i == 0 or p != linha[i - 1]]
    return limpo


def terminais():
    q = f"""[out:json][timeout:120];{AREA}
    (nwr["amenity"="bus_station"](area.a);
     nwr["public_transport"="station"]["bus"="yes"](area.a););
    out center;"""
    dados = overpass(q)
    with open("terminais_osm.csv", "w", newline="", encoding="utf-8-sig") as f:
        w = csv.writer(f, delimiter=";")
        w.writerow(["id_ponto", "nome", "latitude", "longitude", "bairro", "tipo",
                    "fonte", "linhas_referenciadas", "status_validacao",
                    "observacoes", "id_moovit", "url_moovit", "precisao",
                    "fonte_coordenada"])
        for i, el in enumerate(dados["elements"], start=2):
            lat = el.get("lat") or el.get("center", {}).get("lat")
            lon = el.get("lon") or el.get("center", {}).get("lon")
            nome = el.get("tags", {}).get("name", "(sem nome)")
            n = nome.lower()
            if "terminal" in n:
                tipo = "terminal_integracao"
            elif "estaç" in n or "estac" in n:
                tipo = "estacao"
            else:
                tipo = "terminal_integracao"   # confira esses à mão
            w.writerow([f"T{i:03d}", nome, lat, lon, "", "terminal_integracao",
                        "OpenStreetMap", "", "referencial_pendente_conferencia",
                        "Importado do OSM; conferir nome e posição.", "", "",
                        "referencial", f"OSM {el['type']} {el['id']}"])
    print(f"{len(dados['elements'])} terminais/estações encontrados")


def itinerarios():
    q = f"""[out:json][timeout:180];{AREA}
    relation["route"="bus"](area.a);
    out geom;"""
    dados = overpass(q)
    total = 0
    with open("itinerarios.csv", "w", newline="", encoding="utf-8-sig") as f:
        w = csv.writer(f, delimiter=";")
        w.writerow(["id_linha", "sequencia", "id_ponto", "latitude", "longitude",
                    "tipo_registro", "observacao"])
        for rel in dados["elements"]:
            tags = rel.get("tags", {})
            ref = f"{tags.get('ref', 'osm')}-{rel['id']}"
            vias = [m["geometry"] for m in rel["members"]
                    if m["type"] == "way" and m.get("geometry")]
            paradas = [m for m in rel["members"]
                       if m["type"] == "node" and m.get("role", "").startswith("stop")]
            tracado = costurar_vias(vias)
            seq = 1
            for lat, lon in tracado:
                w.writerow([ref, seq, "", f"{lat:.6f}", f"{lon:.6f}", "tracado",
                            f"OSM relation {rel['id']}" if seq == 1 else ""])
                seq += 1
            for p in paradas:
                w.writerow([ref, seq, f"OSM{p['ref']}", f"{p['lat']:.6f}",
                            f"{p['lon']:.6f}", "parada", ""])
                seq += 1
            total += 1
    print(f"{total} relações de ônibus exportadas")


if __name__ == "__main__":
    terminais()
    itinerarios()
