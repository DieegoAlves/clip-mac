# Clip

Gerenciador de histórico da área de transferência (clipboard) para **macOS**, nativo, leve e **100 % local**.
Guarda tudo o que você copia, abre num painel com **⇧⌘V**, busca na hora e cola de volta no app em que você está.

> **Aviso de marca:** o Clip é um projeto **independente e não afiliado** ao app Paste (nem à FiftyThree/Paste Team ou a qualquer
> empresa citada). "Paste", "1Password", "Safari", "Finder", "macOS" e demais nomes são marcas de seus respectivos donos e aparecem
> aqui apenas para descrever compatibilidade ou como exemplo. O Clip é só uma ferramenta pessoal inspirada nesse tipo de produto.

- Licença: [MIT](LICENSE) · Versão atual: **v0.1.0** · [Baixar o app](https://github.com/DieegoAlves/clip-mac/releases/latest)
- Sem rede, sem conta, sem telemetria, sem dependências de terceiros. Dados só no seu Mac.

## Recursos (MVP)

- **Captura universal**: guarda *todas* as representações (UTIs) de tudo que é copiado — texto, texto formatado (RTF/HTML),
  imagens, PDF, arquivos/documentos e até tipos proprietários de apps — e recola idêntico.
- **4 tipos de primeira classe** com preview/thumbnail e busca: **texto**, **imagem**, **PDF** e **documento** (`.docx`, `.pages`,
  `.xlsx`…; thumbnails via ImageIO/QuickLook/PDFKit).
- **Painel ⇧⌘V** que não rouba o foco do app atual (aparece na parte de baixo da tela onde está o mouse, também por cima de apps em tela cheia).
- **Colar** direto no app da frente: **Return** cola como veio · **⇧Return** cola como **texto puro**.
- **Busca instantânea** (SQLite FTS5, ignora acentos: "coracao" acha "coração").
- **Pinboards**: agrupe itens fixados em coleções nomeadas.
- **Excluir com desfazer** (⌫ / ⌘Z), deduplicação (copiar de novo sobe o item), histórico ilimitado.
- **Privacidade por padrão**: não lê conteúdo marcado como confidencial/transitório/gerado automaticamente nem apps como Senhas e 1Password;
  lista de apps ignorados, pausa de captura, apagar histórico.
- **Leve**: app só de barra de menus (sem ícone no Dock); ~13 MB de RAM em repouso, CPU ≈ 0 %, painel abre em ~16 ms com 50 mil itens
  (medições em [`docs/evidence/`](docs/evidence/) e [`docs/perf/`](docs/perf/)).

## Requisitos

| | Instalar o `.app` pronto | Compilar do código |
|---|---|---|
| macOS | **14 (Sonoma) ou superior** | 14+ |
| Mac | **Apple Silicon (arm64)** — o binário publicado só tem arm64 | Apple Silicon ou Intel (compile no seu Mac) |
| Ferramentas | nenhuma | **Command Line Tools** com **Swift 6** (`xcode-select --install`) — Xcode completo **não** é necessário |

---

## Instalação

### Trilha A — baixar o `Clip.app` do Release (mais rápida)

1. Baixe **`Clip-v0.1.0-macOS-arm64.zip`** (e, se quiser conferir, o `.sha256`) na
   [página de Releases](https://github.com/DieegoAlves/clip-mac/releases/latest).
2. (Opcional) confira a integridade, na pasta do download:
   ```sh
   shasum -a 256 -c Clip-v0.1.0-macOS-arm64.zip.sha256     # deve imprimir: ...zip: OK
   ```
3. **Descompacte** (duplo clique no `.zip`) e **mova `Clip.app` para a pasta Aplicativos**.
4. **Libere no Gatekeeper.** O app é assinado com um certificado *autoassinado* (não há Apple Developer ID nem notarização — veja
   [Segurança e confiança](#segurança-e-confiança)), então o macOS vai bloquear a primeira abertura. Escolha **uma** das opções:
   - **Clique com o botão direito** em `Clip.app` › **Abrir** › **Abrir** (no macOS 15+, se não aparecer o botão, tente abrir,
     depois vá em **Ajustes do Sistema › Privacidade e Segurança** e clique em **Abrir Mesmo Assim**); ou
   - pelo Terminal, remova a quarentena:
     ```sh
     xattr -dr com.apple.quarantine /Applications/Clip.app
     open /Applications/Clip.app
     ```
5. O Clip aparece como um ícone na **barra de menus** (não no Dock). Para o recurso de colar sozinho, **conceda Acessibilidade**:
   **Ajustes do Sistema › Privacidade e Segurança › Acessibilidade › ligue o Clip** (se ele não estiver na lista, clique em **＋** e
   escolha `Clip.app`). Sem reiniciar o Clip, ele detecta a permissão em ~1 s.

### Trilha B — compilar do código

```sh
# 1. Command Line Tools (se ainda não tem)
xcode-select --install

# 2. Clonar
git clone https://github.com/DieegoAlves/clip-mac.git
cd clip-mac

# 3. Só se o swift reclamar da licença do Xcode ("You have not agreed to the Xcode license"):
export DEVELOPER_DIR=/Library/Developer/CommandLineTools

# 4. (1×, num Terminal interativo) identidade de assinatura estável
Scripts/make-signing-cert.sh --create   # SÓ na 1ª vez: cria o certificado autoassinado "Clip Local Signing" (chaveiro dedicado)
Scripts/make-signing-cert.sh --trust    # marca como confiável (abre o diálogo de senha/Touch ID do macOS)
Scripts/make-signing-cert.sh --status   # deve dizer: existe e é VÁLIDA

# 5. Compilar, montar o Clip.app, assinar e instalar em ~/Applications
Scripts/build-app.sh
open ~/Applications/Clip.app
```

- `Scripts/build-app.sh --no-install` só gera `build/Clip.app`; `--system` instala em `/Applications`.
- **Por que a identidade (passo 4)?** Com a mesma assinatura em todo build, a permissão de Acessibilidade sobrevive a recompilações.
  Sem a identidade o `build-app.sh` **para** (código 3) em vez de assinar *ad-hoc* ou gerar outro certificado — trocar a identidade
  faz o macOS pedir de novo Acessibilidade e "Colar de outros apps". Só para um teste descartável: `CLIP_ALLOW_ADHOC=1 Scripts/build-app.sh --no-install`.
- **Backup da identidade de assinatura** (faça uma vez, e guarde **fora** do repositório — o `.p12` contém a chave privada; nunca o commite):
  ```bash
  security export -k ~/Library/Keychains/clip-signing.keychain-db -t identities -f pkcs12 -o ~/Documents/clip-signing-backup.p12
  # (pede uma senha para o .p12 — guarde-a no seu gerenciador de senhas)
  # restaurar num Mac novo:
  security create-keychain -p clip-local-signing ~/Library/Keychains/clip-signing.keychain-db
  security import ~/Documents/clip-signing-backup.p12 -k ~/Library/Keychains/clip-signing.keychain-db -T /usr/bin/codesign
  Scripts/make-signing-cert.sh --trust && Scripts/make-signing-cert.sh --status
  ```
  Com a mesma identidade restaurada, as permissões já concedidas ao Clip continuam valendo.
- **macOS 27.3 e a permissão de colar:** o 27.3 dividiu o painel em "Proteção de Sistema e de Apps" e "Acessibilidade". Ainda **não há URL
  confirmada** para o painel novo nem confirmação de em qual lista o Clip (que cola via ⌘V sintético) aparecerá; a partir do 27.3 o Clip abre
  *Privacidade e Segurança* (raiz). Se o colar automático falhar, o Clip só **copia** e pede ⌘V — nada trava. *(Não testado no 27.3: o Mac de
  desenvolvimento está no 27.2.1.)*
- **Área de transferência no macOS 15.4+/27:** se o sistema estiver em "perguntar" ou "negar" para o Clip, o monitor **para de ler** (sem custo de CPU) e o
  menu da barra mostra "Clip não consegue ler a área de transferência — abrir Ajustes". Ao voltar a ser permitido (basta trocar de app ou abrir o menu) a captura retoma sozinha.
- Rodar os testes: `swift test` (89 testes, swift-testing — não precisa de Xcode).
- Guia de verificação manual completo: [`docs/MANUAL-TEST-F2.md`](docs/MANUAL-TEST-F2.md).

---

## Como usar

O Clip roda em segundo plano e guarda tudo o que você copia (⌘C) a partir do momento em que é aberto.

### Abrir o painel e colar

| Tecla | O que faz |
|---|---|
| **⇧⌘V** | abre/fecha o painel (o atalho é configurável nos Ajustes) |
| **← / →** | navega entre os itens |
| **Return** | cola o item selecionado no app da frente, mantendo a formatação original |
| **⇧Return** | cola como **texto puro** (sem formatação) |
| **digitar** ou **⌘F** | busca instantânea — basta começar a digitar |
| **⌫** | exclui o item selecionado (com a busca vazia) · **⌘Z** desfaz |
| **⌘⌫** | exclui o item mesmo com texto na busca |
| **⌘← / ⌘→** | troca de pinboard (Todos ↔ seus pinboards) |
| **Esc** ou clique fora | fecha o painel |
| botão direito no card | colar, fixar em pinboard, excluir |

> Sem a permissão de **Acessibilidade**, o Return ainda funciona, mas em vez de colar sozinho o Clip **copia** o item e avisa
> "Copiado — aperte ⌘V": é só dar ⌘V.

### Pinboards

1. Clique no **＋** no topo do painel (ou botão direito num card › **Fixar em › Novo pinboard…**) e dê um nome, ex.: "Trabalho".
2. Fixe itens: botão direito › **Fixar em › Trabalho** (o card ganha um selo de pino).
3. Clique no chip do pinboard (ou use **⌘→ / ⌘←**) para ver só os itens fixados. Eles persistem após reiniciar.
4. **Desafixar**: botão direito › *Desafixar de…*. **Apagar pinboard**: botão direito no chip — os itens continuam no histórico.

### Ajustes

Menu da barra › **Ajustes…**

- **Atalho** global (clique no botão e pressione a nova combinação; "Restaurar ⇧⌘V").
- **Captura por tipo**: ligue/desligue texto, imagens, PDFs, documentos e "outros" (tipos proprietários).
- **Apps ignorados**: cópias feitas nesses apps nunca entram (já vêm: Senhas, Acesso às Chaves, 1Password, Bitwarden, KeePassXC…).
- **Conteúdo confidencial / transitório**: ignorar o que os apps marcam como senha ou temporário (ligado por padrão).
- **Limite de tamanho por item** (padrão 200 MB).
- **Abrir o Clip ao iniciar a sessão** (login).
- **Pausar captura** (também no menu da barra; o ícone muda enquanto pausado).
- **Apagar histórico…** (pede confirmação).

Os mesmos ajustes funcionam via `defaults`, por exemplo:
`defaults write app.clip.mac maxItemMB -int 200` · `excludedApps -array com.exemplo.App` · `disabledKinds -array other` ·
`hotkey -string "9:768"`.

### Privacidade

- **100 % local e offline:** o Clip **não faz nenhuma conexão de rede**, não tem conta nem telemetria. O código está aqui para auditar.
- Seus dados ficam em `~/Library/Application Support/Clip/` (`clip.sqlite` + `Blobs/` + cache de miniaturas em `Thumbs/`,
  teto de 200 MB). Apagar essa pasta (com o Clip fechado) zera tudo.
- Conteúdo marcado como confidencial/transitório e apps da lista de ignorados **nunca são lidos**.
- ⚠️ Atenção: **navegadores podem não marcar senhas copiadas** como confidenciais. Para senhas, copie do app desktop do gerenciador
  ou adicione o navegador aos apps ignorados.
- O histórico guarda **o que você copia**: depois de copiar algo sensível, exclua o item (⌫) ou use *Apagar histórico…*.

---

## Segurança e confiança

- O `Clip.app` do Release é assinado com um **certificado autoassinado** ("Clip Local Signing") — **não é notarizado pela Apple**.
  Por isso o passo do Gatekeeper na instalação. Se não confia no binário, **compile você mesmo** (Trilha B) e compare/audite o código.
- Há `.sha256` junto do `.zip` para conferir a integridade do download.
- Binário **arm64 apenas** (Apple Silicon). Em Mac Intel, compile do código.

## Solução de problemas

| Sintoma | O que fazer |
|---|---|
| **"Clip não pode ser aberto porque não foi possível verificar o desenvolvedor"** / "está danificado" | Gatekeeper: botão direito › **Abrir**, ou `xattr -dr com.apple.quarantine /Applications/Clip.app`. |
| **O app não abre / não aparece nada** | O Clip só tem ícone na **barra de menus** (e nenhum no Dock). Confira com `pgrep -x Clip`; abra de novo com `open -a Clip`. Em Mac Intel o binário do Release não roda — compile do código. Exige macOS 14+. |
| **Return não cola sozinho** (só copia e mostra "Copiado — aperte ⌘V") | Falta a **Acessibilidade**: Ajustes do Sistema › Privacidade e Segurança › Acessibilidade › ligue o **Clip**. Se já estava ligado e não funciona, desligue, remova com **−**, abra o Clip e conceda de novo (também acontece depois de recompilar com assinatura diferente). |
| **⇧⌘V não faz nada** | O atalho pode estar em conflito com outro app: troque em Ajustes… › Atalho. Confirme que o Clip está rodando (ícone na barra). |
| **`You have not agreed to the Xcode license`** ao compilar | `export DEVELOPER_DIR=/Library/Developer/CommandLineTools` (o `build-app.sh` já tenta isso sozinho) — ou `sudo xcodebuild -license accept` se tiver o Xcode. |
| **`swift: command not found`** | `xcode-select --install` (Command Line Tools com Swift 6). |
| **`ERRO: identidade de assinatura "Clip Local Signing" não encontrada`** (build para) | Tem backup `.p12`? Restaure (seção Backup acima). Existe mas não confiada? `Scripts/make-signing-cert.sh --trust` (Terminal interativo). Instalação nova? `--create` e depois `--trust`. Em seguida `Scripts/make-signing-cert.sh --status` e `Scripts/make-signing-cert.sh --status` e `Scripts/build-app.sh`. |
| Um item não foi capturado | Verifique: captura pausada? Tipo desligado nos Ajustes? App na lista de ignorados? Conteúdo marcado como confidencial? |

## Comandos de desenvolvimento

```sh
swift build                              # compila (debug)
swift test                               # 89 testes
Scripts/build-app.sh --no-install        # release → build/Clip.app → assina
Scripts/perf-soak.sh 600 10              # CPU/RAM/wakeups em repouso (CSV)
swift Scripts/dev-pb.swift text "olá"    # escreve no clipboard real p/ testar a captura
swift build -c release --product clip-seed && .build/release/clip-seed /tmp/seed 10000   # histórico sintético
kill -USR1 $(pgrep -x Clip)              # alterna o painel (mesmo caminho do atalho)
```

## Estrutura

```
Sources/ClipCore      domínio puro: ClipItem, KindDetector, hash de dedup, PrivacyFilter, CapturePolicy
Sources/ClipStorage   SQLite (libsqlite3) + FTS5 + BlobStore
Sources/ClipCapture   ClipboardMonitor (polling adaptativo), CapturePipeline, PasteboardWriter
Sources/ClipPaste     PasteService (UTIs/texto puro + ⌘V via CGEvent), Acessibilidade, atalho global Carbon
Sources/ClipUI        painel NSPanel não-ativante (AppKit puro), cards, thumbnails, Ajustes, PanelModel
Sources/ClipSeed      clip-seed: histórico sintético + benchmark de busca (ferramenta de dev, fora do .app)
Sources/Clip          app de menu bar (NSStatusItem) e fiação
Scripts/              build-app, make-signing-cert, perf-soak, dev-pb, verify-*
docs/                 DECISIONS.md, MANUAL-TEST-F2.md, SPIKE-F0-polling.md, perf/, evidence/, planning/
```

Decisões técnicas: [`docs/DECISIONS.md`](docs/DECISIONS.md) · Planejamento: [`docs/planning/`](docs/planning/)
(`paste-clone-plan.md`, `mvp-essencial.md`, `paste-research.md`) · Teste manual: [`docs/MANUAL-TEST-F2.md`](docs/MANUAL-TEST-F2.md).

## Licença

[MIT](LICENSE) © 2026 Diego Ferreira.
