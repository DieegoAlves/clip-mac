# Paste (pasteapp.io) — Relatório de pesquisa (out/2026)

## 1. Proposta de valor e público
Gerenciador de área de transferência para Mac, iPhone e iPad: salva tudo que você copia (histórico ilimitado), permite buscar, organizar em pinboards e sincroniza entre dispositivos via iCloud privado. Site: "10 anos na App Store", nota 4,5 (16K+ avaliações; a página da App Store US mostra 4,2 com ~1,3K) e elogios de Macworld, 9to5Mac, MacStories. Público: geral, com seções para desenvolvedores (snippets), designers (cores/ícones/links), redatores/marketing e equipes (pinboards compartilhados). Posicionamento recente: clipboard como "memória/contexto" para IA (Intelligent Clipboard, Paste MCP).
Fontes: https://pasteapp.io/ · https://apps.apple.com/app/paste-clipboard-manager/id967805235

## 2. Funcionalidades (agrupadas)

**Histórico do clipboard**
- Histórico ilimitado; retenção configurável só no Mac: 1 dia, 1 semana, 1 mês (padrão), 1 ano ou para sempre. Itens fixados/pinboards não são afetados; reduzir o limite pede confirmação (irreversível). "Erase History" nas Configurações. iOS/iPadOS sem opção de retenção. (/help/control-history-retention)
- Pausar captura (⌘T / menu), com duração selecionável (Advanced Pause Paste, fev/2024).
- Mac captura em segundo plano; iPhone só ao abrir o app, via share extension ou Paste Keyboard; iPad automático quando o Paste fica visível (Split View/Stage Manager/Slide Over). (/help/what-paste-captures)

**Tipos de conteúdo**
- Texto, links, imagens, arquivos e cores (hex de 6 dígitos com "#" ou letra A–F viram swatch; números puros de 6 dígitos ficam texto, evitando códigos de verificação). Links ganham preview/metadados/thumbnail e navegador embutido. Preview de áudio/vídeo e PDF no Quick Look. Imagens podem ser arrastadas/coladas como arquivos (mai/2024). (/help/what-paste-captures, /updates)

**Busca e filtros**
- Busca no histórico completo (⌘F); Power Search (dez/2025): filtros por tipo, app, data (e dispositivo, segundo a App Store), OCR de texto dentro de screenshots/fotos, sugestões entre dispositivos. Filtros por pinboard (mar/2026). Jump to History (abr/2026): do resultado ao ponto original no histórico/pinboard. Tab alterna campo de busca/resultados. (/updates, App Store)

**Pinboards / coleções**
- Pinboards nomeados e coloridos, reordenáveis por arrastar; atalhos ⇧⌘N (novo), ⌘←/→ (navegar); fixar via menu de contexto, seleção múltipla (⌘A, Shift-clique). Apagar um pinboard apaga os itens. Útil para snippets, templates, links, cores. (/help/organize-with-pinboards)
- Pinboards compartilhados (Paste 5.0, mai/2025): convite, controle de permissões, conteúdo sincronizado; base do Paste for Teams. (/updates, /help/shared-pinboards)

**Quick Look / preview**
- Espaço abre Quick Look de texto, imagens, PDFs, links; ⌘O abre link/arquivo; preview rico e editável (jul/2024) com renomear, fixar e compartilhar.

**Paste Stack (colar sequencial)**
- ⇧⌘C ativa; tudo que copiar entra na pilha em ordem; ⌘V cola de cima para baixo entre apps; botão de setas inverte a ordem; copiar item duplicado remove a entrada anterior; remover item pelo menu ou deslizando com dois dedos. Descrito como "pinboard temporário". (/help/using-paste-stack; lançado jul/2020)

**Atalhos de teclado** (/help/keyboard-shortcuts)
- Mostrar/ocultar ⇧⌘V; Esc fecha; ←/→ navegam; ⌘↑/⌘↓ primeiro/último; ⇧← / ⇧→ e ⌘A estendem seleção; Return cola; ⇧Return cola como texto puro; Quick Paste ⌘1–9 e texto puro ⇧⌘1–9; ⌘C copia; Espaço preview; ⌘O abrir; ⌘R renomear; ⌘E editar; ⌘N novo item de texto; Delete apaga; ⌘Z desfaz; ⌘F busca; ⌘T pausa; ⌘, ajustes. Configuráveis: mostrar/ocultar, Paste Stack, navegação de pinboards e a troca dos modificadores do Quick Paste/texto puro.

**Edição de itens**
- Editar (⌘E), renomear/rotular (⌘R, ajuda na busca), criar itens de texto/link novos, editar links no navegador embutido, OCR em imagens, rotação de imagem, seletor de cores, escanear documentos com iPhone (jul/2024). Apple Intelligence (nov/2025): escrever, revisar, reescrever texto dentro do Paste. Alterações sincronizam. (/updates)

**Privacidade e exclusão de apps**
- Settings → Privacy → Ignore Applications (só Mac; só afeta cópias novas; app Senhas da Apple excluído por padrão); "ignorar conteúdo transitório" e "ignorar conteúdo confidencial" (só quando detectável — extensões de navegador podem vazar senhas; recomenda-se copiar do app desktop do gerenciador ou excluir o navegador). Opção "Show during screen sharing" para esconder o Paste em calls/gravações (out/2025). Dados ficam no dispositivo e no iCloud privado do usuário, não em servidores do Paste. (/help/exclude-apps, home, /updates)

**Sync iCloud**
- Histórico e pinboards sincronizam entre Mac/iPhone/iPad no iCloud privado; motor de sync reconstruído no 5.0; funciona junto ao Universal Clipboard (App Store). Há troubleshooting "iCloud sync doesn't work". Reviewers (Macworld) dizem que os itens aparecem quase imediatamente.

**Integração com share sheet / Shortcuts / iOS**
- Action e Share extensions, widget na Home Screen, Universal Search (fev/2021); Siri Shortcuts (abr/2020) e Shortcuts no macOS Monterey (out/2021): recuperar itens, criar itens, fixar em pinboards; **Paste Keyboard** (mai/2022) acessa tudo que foi copiado em qualquer dispositivo; ações em massa no iOS. App também para Vision (App Store).

**Aparência / UI**
- Mac: barra na base da tela (timeline/carrossel horizontal), mais recente primeiro; cada card mostra preview, app de origem (ícone/cor) e hora; altura ajustável arrastando a borda superior; reduzir vira Compact Mode; abre no display ativo. Paste 6 (set/2025): redesign Liquid Glass (OS 26). Menu bar com Pause. Direct Paste (cola direto no app ativo). (/help/paste-on-mac, /updates)

**IA / novidades 2026**
- Paste MCP (jun/2026): servidor MCP local no Mac; Claude Desktop/Code, Codex, Cursor, VS Code, Windsurf ou cliente custom podem buscar histórico, ler itens, salvar itens e criar/gerenciar pinboards; usuário escolhe ferramentas e revoga acesso; setup só no Mac. (/mcp)
- Intelligent Clipboard (28/set/2026): sugere o próximo item a colar com modelo local (Apple Intelligence), requer Mac compatível. (/updates)

## 3. Modelo de negócio e preço
Assinatura com trial de 7 dias (todos os recursos; no site sem cartão) — preço Pessoal (site, ex-impostos): US$ 2,49/mês ou US$ 29,99/ano (-37%) ou **Lifetime** (compra única; na App Store US$ 99,99). App Store também lista mensal US$ 3,99, Family US$ 59,99/ano (até 6 pessoas, só App Store) e "Legacy" US$ 9,99 (planos antigos). Um plano cobre Mac+iPhone+iPad com o mesmo Apple Account. Compra no site gera chave de licença (Direct); também disponível no Setapp (Mac; iOS só em plano com iOS). Team Plan só no site (preço não publicado); educação: 30% off no 1º ano anual. Estratégia: migrou de pago único para assinatura + Lifetime; foco em Teams (set/2025). Requisitos: macOS 14+, iOS/iPadOS 26+ (App Store).
Fontes: https://pasteapp.io/pricing · App Store · https://pasteapp.io/blog/best-clipboard-manager-for-mac

## 4. Diferenciais vs concorrentes
(Tabela vem do blog do próprio Paste — fonte parcial, preços de out/2026; conferir.)
| App | Preço | Sync iOS | Limites |
|---|---|---|---|
| Maccy | Grátis (MIT); US$ 9,99 na App Store | Não | Minimalista, texto/imagem, pin simples, Mac only |
| Raycast | Free; Pro US$ 8–10/mês | Não (Mac/Windows) | Clipboard é um módulo do launcher; free guarda 3 meses; menos visual |
| CopyClip 2 | US$ 7,99 único | Não | Só texto, até 9.999 clips |
| Pastebot | US$ 39 direto (+US$ 19/ano) / US$ 24,99/ano App Store | Sem app iOS | Foco em transformação de texto (filtros/regras); 14d trial; atualização lenta segundo a fonte |
| Paste | trial 7d; US$ 29,99/ano ou 99,99 lifetime | **Sim** | Só Apple; sem Windows/Android |

Diferenciais do Paste: (1) único da lista com histórico pesquisável sincronizado Mac+iPhone+iPad (+ Paste Keyboard); (2) UI visual de carrossel com previews ricos, cores, apps de origem; (3) pinboards compartilháveis/colaboração e plano Teams; (4) busca avançada com OCR e filtros; (5) edição/IA local (Apple Intelligence) e MCP para agentes de IA; (6) privacidade via iCloud privado. Contras: preço recorrente (frequente barreira, segundo usuários no Product Hunt) e ecossistema só Apple; Maccy vence em gratuidade/leveza; Raycast se já usa launcher; Pastebot em transformação de texto. Reviews citam velocidade, busca e atalhos configuráveis; uma avaliação recente na App Store reclama de bug de cópia repetida e suporte fraco. Não achei teste comparativo independente dos quatro.

## Fontes
- https://pasteapp.io/ · /pricing · /updates · /help (e /help/keyboard-shortcuts, using-paste-stack, what-paste-captures, exclude-apps, control-history-retention, organize-with-pinboards, paste-on-mac) · /mcp · /blog/best-clipboard-manager-for-mac
- https://apps.apple.com/app/paste-clipboard-manager/id967805235
- https://www.macworld.com/article/804417/paste-review.html
- https://www.macstories.net/reviews/paste-the-clipboard-management-utility-gets-an-elegant-new-design-on-the-mac/
- https://eshop.macsales.com/blog/96270-paste-the-visual-clipboard-manager-for-mac-iphone-and-ipad/
- https://www.asianefficiency.com/technology/best-ai-clipboard-managers-mac/ · https://www.producthunt.com/p/general/best-clipboard-manager-for-mac
- Lacunas: /features retornou 404; não li o texto das reviews Macworld/MacStories diretamente (só via resumo de busca); preço Team não publicado.
