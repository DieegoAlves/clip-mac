# Spike F0 (b) — polling do `changeCount`, CPU/RAM em repouso e risco R1

Ambiente: MacBook M2 Pro, macOS 26.6.2 (25G83), Swift 6.4 (CLT), build **release**, assinado ad-hoc
(`designated => identifier "app.clip.mac"`), instalado em `~/Applications/Clip.app`.
Ferramentas (sem Xcode/Instruments): `footprint -p <pid> --format bytes`, `ps -o cputime`, `top -stats cpu,idlew`,
`heap`, `leaks`, `vmmap`. Script: `Scripts/perf-soak.sh` · dados brutos: `docs/perf/idle-soak-1.csv`.

## 1. Repouso (nenhuma cópia durante a janela) — meta: CPU ~0 %, teto < 0,5 %

Janela de **857 s (14 min 17 s)**, 39 amostras, histórico vazio, nenhum toque no clipboard, passando por
todos os degraus do timer adaptativo (0,4 s → 0,8 s @2 min → 1,5 s @5 min → 2,0 s @10 min), `leeway` 25 %:

| Fase (intervalo do timer) | janela | CPU média (Δ cputime/Δ parede)* |
|---|---|---|
| base 0,4 s | 0–112 s | 0,018 % |
| 0,8 s | 135–292 s | 0,013 % |
| 1,5 s | 315–585 s | 0,033 % (ruído: 0,09 s de CPU acumulada, resolução do `ps` = 10 ms) |
| 2,0 s | 607–855 s | 0,012 % |
| **janela inteira** | 857 s | **0,021 %** (0,18 s de CPU em 857 s) |

\* a diferença entre fases está na resolução do `ps` (0,01 s); o dado confiável é o total. `top` mostrou 0,0 % em
todas as 39 amostras e **0 wakeups ociosos/s** (coluna IDLEW) em todas.

| RAM (`footprint`) | valor |
|---|---|
| início | 13,49 MB |
| fim (14 min) | 13,91 MB (mín 13,42 · máx 13,91 · Δ +0,42 MB, de aquecimento de libs, sem tendência) |
| depois de 6 capturas pequenas (texto/imagem 265 KB/PDF/docx/html), app recém-reaberto | 13,1 MB |
| threads | 4–5 · sockets de rede abertos: **0** (`lsof -i`) |

**Veredito vs orçamento 3.14.1:** CPU em repouso 0,021 % (alvo < 0,1 %, teto 0,5 %) ✔ · RAM ≈ 14 MB (alvo 50–80 MB,
teto 100 MB; sem painel/10k itens ainda) ✔ · wakeups além do timer: nenhum medível ✔.
**Pendente:** o gate da F1 pede 1 h de ocioso e a F2 24 h — esta rodada foi de 14 min; rodar
`Scripts/perf-soak.sh 3600 30` antes de fechar a F1 e o soak de 24 h na F2. Sem histórico de 10k itens ainda
(F0 (d), busca/RAM com 100k itens, não era escopo desta etapa).

Decisões que esses números sustentam: polling a 0,4 s já custa ~0,02 % de CPU, então os degraus adaptativos são
bônus de eficiência (não necessários para o teto); mantidos por custo ~zero e por reduzirem wakeups.

## 2. Captura sob carga — o que foi medido

- Captura de itens comuns (texto, rich/HTML, imagem TIFF 265 KB, PDF 12 KB, arquivo-URL `.docx`/`.pdf`, tipo
  proprietário): todos persistidos, nenhuma variação visível de RAM.
- **Item grande (50 MB proprietário):** `footprint` foi de 13 MB → **113 MB** e **ficou lá** (pico 163 MB). A causa
  **não é código do Clip**: reproduzido num CLI de 30 linhas (`NSPasteboard.general.pasteboardItems` →
  `item.data(forType:)` em item de 40 MB → +80 MB; `autoreleasepool`, leitura em nível de pasteboard e
  `malloc_zone_pressure_relief` não reduzem). O AppKit mantém ~**2× o tamanho** do item em cache dentro do processo
  (`heap`: um `CFData (Bytes Storage)` de 50 MB vivo; `leaks`: sem vazamento do Clip, só XPC do sistema).
  Impacto: critério 5d ("sem pico residual > ~3× thumbnail") **não passa** para itens grandes. Mitigações a avaliar
  na F2, em ordem de custo: (1) limite padrão menor (ex.: 25–50 MB) — hoje 200 MB como no plano; (2) ler itens
  grandes pela API CF do Pasteboard Manager (uma cópia, `CFData` liberável); (3) delegar leituras grandes a um
  processo auxiliar descartável. Para texto/imagens/PDF/docx típicos (≤ poucos MB) o custo é irrelevante.

## 3. R1 — privacidade do pasteboard no macOS 26.6.2

- O app (agente `LSUIElement`, em segundo plano) **leu o conteúdo de todas as cópias** (texto, imagem, PDF, file-url,
  HTML, proprietário) sem nenhuma falha de leitura e **sem que o processo ficasse bloqueado esperando permissão**.
  O `accessBehavior` (macOS 15.4+) lido por um CLI neste Mac é `2` (`alwaysAllow`).
- **Ressalva:** a sessão estava **bloqueada** (`CGSSessionScreenIsLocked = true`) durante toda a verificação, então
  não foi possível ver se o macOS mostra algum alerta de "acesso à área de transferência" para o Clip numa sessão
  desbloqueada. Reverificar uma vez com a tela desbloqueada (ver *Pendências*). A detecção por `changeCount` não leu
  nada sem mudança (teste unitário `doesNotReadWhenChangeCountIsUnchanged`).
- Decisão provisória: seguir com **polling de `changeCount` + leitura integral na mudança** (sem a API `detect`).

## 4. Outros achados

- **Sessão bloqueada ≠ sessão inativa**: com a tela bloqueada, o monitor continua capturando (as notificações
  `screensDidSleep`/`sessionDidResignActive` não disparam); o app da frente é `loginwindow`. Por isso todos os itens da
  verificação têm `source_name = loginwindow`. **Não foi possível validar a atribuição do app de origem com um app real
  em primeiro plano** (Finder/Preview/Safari) — fica para a verificação com tela desbloqueada; a lógica é testada por
  injeção do resolvedor.
- **Dado "prometido" some com o processo**: escrever `NSURL` via `writeObjects` deixa `public.file-url` como promessa
  do processo escritor; se ele sai, o pasteboard fica vazio. O Finder fica vivo e entrega o dado; para o monitor isso
  reforça ler logo após a mudança (debounce de 50 ms, já assim). `dev-pb.swift` escreve `public.file-url` de forma eager.
- `NSPasteboard` recusa file-url de caminho com acento em NFC que não casa com o nome NFD do disco: teste com nomes ASCII.

## Pendências desta spike

1. Soak de 1 h (gate F1) e, depois, 24 h (F2).
2. Reverificar com tela desbloqueada: alerta de privacidade do pasteboard (R1) e app de origem real.
3. Cópia real feita pelo Finder/Preview/Safari/Pages (hoje: mesmos tipos de pasteboard escritos por script).
