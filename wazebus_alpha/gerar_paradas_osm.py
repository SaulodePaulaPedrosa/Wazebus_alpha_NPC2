#!/usr/bin/env python3
"""
Importa paradas de ônibus de Manaus (OpenStreetMap) e junta ao pontos_onibus.csv.

Uso, na raiz do projeto (com internet):
    pip install requests
    python gerar_paradas_osm.py

- Faz backup em pontos_onibus.csv.bak2
- Não duplica pontos que já existem (mesmo id_ponto)
- Preenche linhas_referenciadas quando as relações de ônibus do OSM citam a parada
Dados © OpenStreetMap contributors (ODbL).
"""
import csv
import shutil
from collections import defaultdict

import requests

ARQ = "assets/dados de transporte/pontos_onibus.csv"
OVERPASS = "https://overpass-api.de/api/interpreter"
AREA = 'area["name"="Manaus"]["boundary"="administrative"]->.a;'

CABECALHO = ["id_ponto", "nome", "latitude", "longitude", "bairro", "tipo",
             "fonte", "linhas_referenciadas", "status_validacao", "observacoes",
             "id_moovit", "url_moovit", "precisao", "fonte_coordenada"]


def overpass(q):
    r = requests.post(OVERPASS, data={"data": q}, timeout=240,
                      headers={"User-Agent": "WazeBus/1.0 (projeto extensionista)"})
    r.raise_for_status()
    return r.json()


def linhas_por_parada():
    """node id -> conjunto de números de linha que citam essa parada."""
    q = f"""[out:json][timeout:180];{AREA}
    relation["route"="bus"](area.a);
    out body;"""
    mapa = defaultdict(set)
    for rel in overpass(q)["elements"]:
        ref = rel.get("tags", {}).get("ref")
        if not ref:
            continue
        for m in rel["members"]:
            if m["type"] == "node" and m.get("role", "").startswith(("stop", "platform")):
                mapa[m["ref"]].add(ref)
    return mapa


def paradas():
    q = f"""[out:json][timeout:180];{AREA}
    (node["highway"="bus_stop"](area.a);
     node["public_transport"="platform"]["bus"="yes"](area.a););
    out;"""
    return overpass(q)["elements"]


def main():
    shutil.copy(ARQ, ARQ.replace(".csv", ".csv.bak2"))

    with open(ARQ, encoding="utf-8-sig", newline="") as f:
        linhas = list(csv.reader(f, delimiter=";"))
    cab, dados = linhas[0], linhas[1:]
    existentes = {r[0] for r in dados if r}

    refs = linhas_por_parada()
    novos = 0
    for el in paradas():
        id_ponto = f"OSM{el['id']}"
        if id_ponto in existentes:
            continue
        nome = el.get("tags", {}).get("name", "Parada sem nome")
        linhas_ref = "|".join(sorted(refs.get(el["id"], [])))
        dados.append([id_ponto, nome, el["lat"], el["lon"], "", "ponto_de_onibus",
                      "OpenStreetMap", linhas_ref, "referencial_pendente_conferencia",
                      "Importado do OSM; conferir posição.", "", "", "referencial",
                      f"OSM node {el['id']}"])
        novos += 1

    with open(ARQ, "w", encoding="utf-8-sig", newline="") as f:
        w = csv.writer(f, delimiter=";")
        w.writerow(cab)
        w.writerows(dados)
    print(f"{novos} paradas novas adicionadas. Total: {len(dados)}")


if __name__ == "__main__":
    main()