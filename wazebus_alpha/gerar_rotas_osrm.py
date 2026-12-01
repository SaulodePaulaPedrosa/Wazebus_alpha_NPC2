#!/usr/bin/env python3
"""
Gera trajetos aproximados de linhas seguindo as ruas, a partir de uma lista
de pontos (terminais já cadastrados ou coordenadas), usando o OSRM.

Uso (na raiz do projeto, com internet):
    pip install requests
    python gerar_rotas_osrm.py

Entrada: rotas_terminais.csv  (na raiz do projeto), separado por ;
    linha;pontos
    T3-T1;T022|T037
    T5-Centro;T021|-3.1100,-60.0100|T001

  - linha  : nome que aparecerá no seletor do app
  - pontos : sequência separada por |, cada ponto é um id do pontos_onibus.csv
             (ex.: T022) ou uma coordenada "lat,lon" (ex.: -3.1100,-60.0100)
             Use coordenadas intermediárias para forçar o caminho por uma avenida.

Saída: atualiza assets/dados de transporte/itinerarios.csv
  (substitui as linhas com o mesmo nome; faz backup em itinerarios.csv.bak3)

AVISO: o OSRM usa o servidor público de demonstração e o perfil de carro.
O resultado é APROXIMADO (não considera faixas exclusivas nem desvios do
ônibus). Serve para protótipo; declare isso ao apresentar o trabalho.
Dados de ruas © OpenStreetMap contributors (ODbL).
"""
import csv
import shutil
import time

import requests

PONTOS = "assets/dados de transporte/pontos_onibus.csv"
ITIN = "assets/dados de transporte/itinerarios.csv"
ENTRADA = "rotas_terminais.csv"
OSRM = "https://router.project-osrm.org/route/v1/driving/"
CAB = ["id_linha", "sequencia", "id_ponto", "latitude", "longitude",
       "tipo_registro", "observacao"]


def ler_pontos():
    with open(PONTOS, encoding="utf-8-sig", newline="") as f:
        d = {}
        for r in csv.DictReader(f, delimiter=";"):
            try:
                d[r["id_ponto"]] = (float(r["latitude"]), float(r["longitude"]))
            except (ValueError, KeyError, TypeError):
                pass
        return d


def resolver(item, pontos):
    """Devolve (id_ponto_ou_vazio, lat, lon)."""
    item = item.strip()
    if item in pontos:
        lat, lon = pontos[item]
        return item, lat, lon
    try:
        lat, lon = (float(x) for x in item.split(","))
        return "", lat, lon
    except ValueError:
        raise SystemExit(f"Ponto desconhecido: '{item}' "
                         f"(use um id do pontos_onibus.csv ou 'lat,lon')")


def rota(pts):
    coords = ";".join(f"{lon},{lat}" for _, lat, lon in pts)
    r = requests.get(OSRM + coords,
                     params={"overview": "full", "geometries": "geojson"},
                     timeout=60,
                     headers={"User-Agent": "WazeBus/1.0 (projeto academico)"})
    r.raise_for_status()
    dados = r.json()
    if dados.get("code") != "Ok":
        raise RuntimeError(dados.get("message", dados.get("code")))
    return dados["routes"][0]["geometry"]["coordinates"]  # [lon, lat]


def main():
    pontos = ler_pontos()
    shutil.copy(ITIN, ITIN + ".bak3")

    with open(ENTRADA, encoding="utf-8-sig", newline="") as f:
        pedidos = [r for r in csv.DictReader(f, delimiter=";") if r.get("linha")]

    with open(ITIN, encoding="utf-8-sig", newline="") as f:
        existentes = list(csv.reader(f, delimiter=";"))[1:]
    ids_novos = {p["linha"].strip() for p in pedidos}
    saida = [r for r in existentes if r and r[0] not in ids_novos]

    for p in pedidos:
        linha = p["linha"].strip()
        pts = [resolver(x, pontos) for x in p["pontos"].split("|") if x.strip()]
        if len(pts) < 2:
            print(f"{linha}: precisa de pelo menos 2 pontos, ignorada")
            continue
        try:
            geo = rota(pts)
        except Exception as e:
            print(f"{linha}: ERRO no OSRM ({e}), ignorada")
            continue

        seq = 1
        for lon, lat in geo:
            saida.append([linha, seq, "", f"{lat:.6f}", f"{lon:.6f}", "tracado",
                          "gerado via OSRM (aproximado)" if seq == 1 else ""])
            seq += 1
        for id_ponto, lat, lon in pts:
            if id_ponto:  # só terminais/pontos cadastrados viram parada
                saida.append([linha, seq, id_ponto, f"{lat:.6f}", f"{lon:.6f}",
                              "parada", ""])
                seq += 1
        print(f"{linha}: {len(geo)} vértices")
        time.sleep(1)  # gentileza com o servidor público

    with open(ITIN, "w", encoding="utf-8-sig", newline="") as f:
        w = csv.writer(f, delimiter=";")
        w.writerow(CAB)
        w.writerows(saida)
    print("Pronto.")


if __name__ == "__main__":
    main()