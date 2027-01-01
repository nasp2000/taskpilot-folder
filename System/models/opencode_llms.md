# OpenCode LLMs — Go + Free

*Gerado automaticamente. Sobrescreve sempre.*

_Para escolher um modelo: escreve um NÚMERO na coluna `Sel`_
_(`1` = primeira preferência, `2` = segunda, ...). `-` = não escolhido._
_A Joana usa os modelos por ordem do número (menor primeiro); primeiro a_
_lista Free, depois a Go. As escolhas sobrevivem aos updates diários e só_
_desaparecem se o modelo sair da lista nesse dia._

## Highlights (Go, today)

| Criteria | Top 3 |
|---|---|
| **Mais baratos** (saída pesa 3x) | Beam Contributor (0.00 $/1M) · Jev 1.16 (0.01 $/1M) · Jev 1.14 (0.01 $/1M) |
| **Duram mais** (incluídos/mês) | GLM-5.3 (200/mês) · DeepSeek V4.1 Flash 1214 (100/mês) · Hy4.1 flash (100/mês) |
| **Melhor valor** (≥30/mês, mês por $/1M) | Hy4.1 flash (100/mês · 0.23 $/1M) · MiMo-V2.6-Flash (60/mês · 0.25 $/1M) · Muse Ember 1.1 (60/mês · 0.28 $/1M) |
| **Mais usados** (30 dias) | DeepSeek V4.1 Flash 1214 (8831 msgs/30d) · Hy4.1 flash (73 msgs/30d) |

_«Duram mais» = pedidos incluídos por mês no Go; «mais usados» = mensagens reais na base do OpenCode nos últimos 30 dias._

## Go — best value to use more often per month

_Fonte: https://opencode.ai/zen/go/v1/models. No config: `opencode-go/<id>`._

| Sel | # | Model | ID | Included/month | Input $/1M | Output $/1M | Usage 30d |
|---|---|---|---|---|---|---|---|
| - | 1 | GLM-5.3 | glm-5.3 | 200 | 1.4 | 4.4 | - |
| - | 2 | DeepSeek V4.1 Flash 1214 | deepseek-v4.1-flash | 100 | 0.15 | 0.6 | 8831 |
| - | 3 | Hy4.1 flash ★ | hy4-flash | 100 | 0.07 | 0.281 | 73 |
| - | 4 | GLM-5.3-Flash | glm-5.3-flash | 60 | 0.15 | 0.5 | - |
| - | 5 | MiMo-V2.6-Flash | mimo-v2.6-flash | 60 | 0.14 | 0.28 | - |
| - | 6 | MiniMax-M3 | minimax-m3 | 60 | 0.3 | 1.2 | - |
| - | 7 | Qwen3.7 Plus | qwen3.7-plus | 60 | 0.4 | 1.6 | - |
| - | 8 | Kimi K3.1 Pro | kimi-k3.1-pro | 60 | 2 | 10 | - |
| - | 9 | LongCat-2.5 | longcat-2.5 | 60 | 0.3 | 1.2 | - |
| - | 10 | Muse Ember 1.1 | muse-ember-1.1 | 60 | 0.07 | 0.35 | - |
| - | 11 | SubQ Savant 1.4 | subq-savant-1.4 | 60 | 0.1 | 0.5 | - |
| - | 12 | SubQ Savant 1.5 | subq-savant-1.5 | 60 | 0.1 | 0.5 | - |
| - | 13 | Qwen3.8 Flash | qwen3.8-flash | 30 | 0.15 | 0.47 | - |
| - | 14 | MiniMax M3.1 Flash | minimax-m3.1-flash | 20 | 0.15 | 0.6 | - |
| - | 15 | DeepSeek V4.1 Flash 1214 Fast | deepseek-v4.1-flash-fast | 20 | 0.3 | 1.2 | - |
| - | 16 | DeepSeek V4 Pro | deepseek-v4-pro | 15 | 0.66 | 1.98 | - |
| - | 17 | Grok 4.7 | grok-4.7 | 15 | 2 | 6 | - |
| - | 18 | GPT-5.6 Luna | gpt-5.6-luna | 15 | 0.2 | 1.2 | - |
| - | 19 | GPT-6 Luna | gpt-6-luna | 15 | 0.1 | 0.5 | - |
| - | 20 | Claude Haiku 5.5 | claude-haiku-5-5 | 15 | 0.1 | 0.5 | - |
| - | 21 | Kimi K3 | kimi-k3 | 15 | 3 | 15 | - |
| - | 22 | MiMo-V2.6-Pro | mimo-v2.6-pro | 15 | 0.435 | 0.87 | - |
| - | 23 | Qwen3.8 Max | qwen3.8-max | 15 | 2 | 6 | - |
| - | 24 | Gemini 4 Argon | gemini-4-argon | 15 | 4 | 20 | - |
| - | 25 | Hy4 | hy4 | 15 | 0.834 | 2.501 | - |
| - | 26 | Qwen4 Max | qwen4-max | 15 | 1.5 | 4.5 | - |
| - | 27 | Step 5 | step-5 | 15 | 1 | 2.7 | - |
| - | 28 | GLM-5.4 | glm-5.4 | 15 | 1.4 | 4.4 | - |
| - | 29 | MiniMax M4 | minimax-m4 | 15 | 0.8 | 3.1 | - |
| - | 30 | Kimi K3.2 Flash | kimi-k3.2-flash | 15 | 0.3 | 1.2 | - |
| - | 31 | Jev 1.14 | jev-1.14 | 10 | 0.042 | 0 | - |
| - | 32 | Gemini Decision 1 | gemini-decision-1 | 10 | 0.1 | 0 | - |
| - | 33 | GPT-6 Luna Decision | gpt-6-luna-decision | 10 | 0.1 | 0 | - |
| - | 34 | text-embedding-3-small | text-embedding-3-small | 10 | 0.02 | 0 | - |
| - | 35 | Qwen3 Embedding 8B | qwen3-embedding-8b | 10 | 0.01 | 0 | - |
| - | 36 | Gemini Embedding 2 | gemini-embedding-2 | 10 | 0.2 | 0 | - |
| - | 37 | Gemini Decision 2 | gemini-decision-2 | 10 | 0.1 | 0 | - |
| - | 38 | Jev 1.16 | jev-1.16 | 10 | 0.021 | 0 | - |
| - | 39 | Beam Contributor | beam-contributor | 0 | 0 | 0 | - |

_★ recomendado: Hy4.1 flash — 100/mês · 0.23 $/1M (melhor valor entre os escolhidos)._

## Free highlights (measured, not declared)

_A quota free é partilhada; «dura mais» = menos tokens por mensagem no mesmo plafond._

| Criteria | Top 3 |
|---|---|
| **Gastam menos por mensagem** | big-pickle (3582 tok/msg) · deepseek-v4.1-flash-free (6624 tok/msg) · gemini-flash-lite-latest (31409 tok/msg) |
| **Mais usados** (30 dias) | deepseek-v4.1-flash-free (1454 msgs) · big-pickle (1101 msgs) · gemini-flash-lite-latest (287 msgs) |

## Free — free models (Go + Zen)

_Fontes: https://opencode.ai/docs/pt-br/zen/ (+ Go). `big-pickle` incluído._

| Sel | # | Model | ID | Fonte | Usage 30d | tok/msg | Nota |
|---|---|---|---|---|---|---|---|
| 4 | 1 | Big Pickle | big-pickle | zen | 1101 | 3582 | temporary |
| - | 2 | Crux-Alpha Free | crux-alpha-free | zen | - | - | temporary |
| 1 | 3 | DeepSeek V4.1 Flash 1214 Free | deepseek-v4.1-flash-free | zen | 1454 | 6624 | temporary |
| - | 4 | Flint 1.1 Free | flint-v1.1-free | zen | - | - | temporary |
| - | 5 | Gemini 2.5 Flash | gemini-2.5-flash | google | - | - | fast · free Google |
| - | 6 | Gemini 2.5 Flash Lite | gemini-2.5-flash-lite | google | - | - | mais fast, more requests/day · free Google |
| 2 | 7 | Gemini 3.8 Flash | gemini-3.8-flash | google | 4 | - | fast · free Google |
| - | 8 | Gemini Flash Latest | gemini-flash-latest | google | - | - | fast · free Google |
| 3 | 9 | Gemini Flash Lite Latest | gemini-flash-lite-latest | google | 287 | 31409 | mais fast, more requests/day · free Google |
| - | 10 | Gemini Pro Latest | gemini-pro-latest | google | - | - | mais lento, menos pedidos/dia · free Google |
| - | 11 | Hy4.1 flash Free | hy4-flash-free | zen | - | - | temporary |
| - | 12 | Iceman Contributor Free | iceman-contributor-free | go | - | - |  |
| - | 13 | Iceman Free | iceman-free | zen | - | - | temporary |
| - | 14 | Jev 1.13 Free | jev-1.13-free | zen | - | - | temporary |
| - | 15 | MiMo-V2.6-Flash Free | mimo-v2.6-flash-free | zen | - | - | temporary |
| - | 16 | Muse Ember 1.1 Free | muse-ember-1.1-free | zen | - | - | temporary, certain regions only |
| - | 17 | Nemotron 3.5 Lightning Free | nemotron-3.5-lightning-free | zen | - | - | temporary |
| - | 18 | Nemotron 3.5 Super VL Free | nemotron-3.5-super-vl-free | zen | - | - | temporary |
| - | 19 | Tidepool Alpha Free | tidepool-alpha-free | zen | - | - | temporary |

