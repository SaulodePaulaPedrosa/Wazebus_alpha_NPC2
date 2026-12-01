import csv, shutil

ARQ = "assets/dados de transporte/pontos_onibus.csv"
shutil.copy(ARQ, ARQ + ".bak")

novo_tipo = {}
for t in ["T004","T005","T006","T011","T018"]:
    novo_tipo[t] = "ponto_de_onibus"
for t in ["T015","T026","T028","T034","T036","T039"]:
    novo_tipo[t] = "estacao"
for t in ["T016","T017","T031","T032","T033","T038"]:
    novo_tipo[t] = "plataforma"

apagar = {"T002","T007","T009","T010","T014","T019","T027","T029","T035"}

with open(ARQ, encoding="utf-8-sig", newline="") as f:
    linhas = list(csv.reader(f, delimiter=";"))

saida = [linhas[0]]
for r in linhas[1:]:
    if not r or r[0] in apagar:
        continue
    if r[0] in novo_tipo:
        r[5] = novo_tipo[r[0]]
    saida.append(r)

with open(ARQ, "w", encoding="utf-8-sig", newline="") as f:
    csv.writer(f, delimiter=";").writerows(saida)

print("Pronto:", len(saida) - 1, "pontos")