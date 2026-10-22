# Roteiro de teste manual — F2 (o que só o dono consegue exercitar)

Automatizado e provado em `swift test` (88 testes) e nos scripts: lógica de busca, pinboards, soft delete/⌘Z, seleção de UTIs
no recolar, texto puro, mapeamento dos Ajustes, thumbnails (ImageIO/QuickLook/PDFKit), cache em disco, renderização offscreen
do painel, abertura do painel no app real (via sinal), RAM, tempo e leaks. **Não** automatizável nesta máquina enquanto a sessão
está bloqueada / sem permissões concedidas: tudo abaixo precisa de você, com a tela desbloqueada.

## 0. Preparar (1× — Terminal interativo)
```sh
cd ~/overclock/clip-mac
export DEVELOPER_DIR=/Library/Developer/CommandLineTools        # se o swift reclamar da licença do Xcode
Scripts/make-signing-cert.sh --trust        # pede senha/Touch ID; torna a identidade "Clip Local Signing" válida
Scripts/make-signing-cert.sh --status       # deve dizer: existe e é VÁLIDA
Scripts/build-app.sh                         # agora assina com a identidade estável (sem o aviso de ad-hoc)
codesign -dv ~/Applications/Clip.app 2>&1 | grep -E "Signature|Authority"   # NÃO deve ser "Signature=adhoc"
open ~/Applications/Clip.app
```

## 1. Painel, atalho e foco (critério 6)
1. Abra o TextEdit (documento novo) e digite algo. Aperte **⇧⌘V** → o painel sobe na parte de baixo da tela onde o mouse está;
   o cursor do TextEdit **continua piscando/ativo** (o app da frente não mudou — confira o nome na barra de menus).
2. **Esc** fecha. Abra de novo e **clique fora** → fecha. Abra e troque de app com ⌘Tab → fecha.
3. Segundo monitor: mova o mouse para a outra tela e aperte ⇧⌘V → abre naquela tela. App em tela cheia (Safari ⌃⌘F): abre por cima.
4. Ajustes… (menu da barra › Ajustes…) → **Atalho**: clique no botão, pressione ⌥⌘C → o painel passa a abrir com ele; "Restaurar ⇧⌘V".

## 2. Colar e Acessibilidade (critérios 7, 8, 15)
1. **Sem permissão** (antes de conceder): copie "teste um" (⌘C), abra o painel, **Return** → o painel fecha, aparece o aviso "Copiado —
   aperte ⌘V", e ⌘V manual cola. Clique **Conceder permissão…** → conceda em Ajustes do Sistema › Privacidade › Acessibilidade.
   Sem reiniciar o Clip, o toast "Acessibilidade concedida" aparece em até ~1 s.
2. **Com permissão**: Return cola sozinho. **⇧Return** cola como texto puro (copie texto formatado do Safari/Pages e compare).
3. Repita Return em: **Notes, TextEdit, Safari (campo de texto), Xcode, Slack, Terminal**. Anote qual falhar.
4. **Sobrevive a rebuild** (critério 15): `Scripts/build-app.sh` de novo → ⇧⌘V → Return ainda cola sem novo prompt.
   (Se pedir de novo: a assinatura não ficou estável — rode `Scripts/make-signing-cert.sh --status`.)

## 3. Tipos de primeira classe (critérios 1d–1i)
| Faça | Esperado no painel |
|---|---|
| Safari: selecione um parágrafo, ⌘C | card **Texto** com o trecho; digite uma palavra do trecho → só ele sobra; Return no Notes mantém negrito/links; ⇧Return = texto puro |
| Preview: abra uma imagem, ⌘C; e um screenshot ⌃⇧⌘4 | card **Imagem** com thumbnail e `largura × altura`; digite "Preview" → acha; Return no Notes/Keynote cola a mesma imagem |
| Preview: copie uma página/seleção de PDF | card **PDF** com a 1ª página |
| Finder: ⌘C num `.pdf` | card PDF com thumbnail + nome do arquivo; digite parte do nome → acha |
| Finder: ⌘C num `.docx`/`.pages`/`.xlsx`/`.key` | card **Documento** com thumbnail do QuickLook + nome; digite o nome → acha; Return numa pasta do Finder cola o arquivo |
| Pages/Word: copie um trecho | card com ícone do app + trecho; Return no mesmo app reproduz a formatação |
| Excel: copie um intervalo / Figma: copie um frame / Keynote: um objeto | card genérico/texto; Return no app de origem cola idêntico |

## 4. Pinboards, exclusão, busca (critérios 9–11)
1. Botão **＋** no topo (ou botão direito num card › Fixar em › Novo pinboard…): crie "Trabalho". Fixe dois cards (botão direito › Fixar em › Trabalho)
   → selo de pino no card. Clique no chip **Trabalho** → só os fixados; **⌘→/⌘←** alterna entre Todos e pinboards. Reinicie o Clip → continuam lá.
2. Botão direito › Desafixar de › Trabalho. Botão direito no chip › Apagar pinboard… (os itens continuam no histórico).
3. Selecione um card, **⌫** (com a busca vazia) → some; **⌘Z** → volta no mesmo lugar. Com texto na busca, ⌫ edita o texto (⌘⌫ exclui o card).
4. Digite no painel (sem clicar em nada) → filtra na hora; **⌘F** foca a busca; acentos funcionam ("coracao" acha "coração").
5. Ajustes › **Apagar histórico…** → confirma → painel vazio ("Nada copiado ainda").

## 5. Ajustes e privacidade (critérios 3, 4, 12)
- Desligue "Imagens" nos Ajustes, copie uma imagem → **não** entra; ligue de volta → entra.
- Adicione o Notes em "Apps ignorados" → copiar no Notes não entra. Remova → entra.
- 1Password/Senhas: copie uma senha → **não** entra (conteúdo confidencial). Pausar captura (menu da barra) → nada novo entra; ícone muda.
- "Abrir o Clip ao iniciar a sessão": ative, saia e entre de novo na sessão (ou veja em Ajustes do Sistema › Geral › Itens de Início).

## 6. Pendências de medição que exigem tempo/uso real
- **R1 reverificado com a tela desbloqueada**: ao copiar, o macOS mostrou algum alerta de "acesso à área de transferência" para o Clip? (D-11)
- App de origem real (Finder/Preview/Safari) aparece certo no card (a verificação automatizada só teve `loginwindow`).
- Soak de **24 h** com 10k itens (`Scripts/perf-soak.sh 86400 600`) e **uso normal por 3 dias** sem crash; itens grandes (PDF/docx de 50 MB — D-10).
