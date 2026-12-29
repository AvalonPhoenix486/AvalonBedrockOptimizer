# Viabilidade: informacoes contextuais do item segurado (1.26.71.1)

**ATUALIZACAO 2026-12-28 (v0.7.0): durabilidade ATUAL do item selecionado e possivel so com Resource Pack (JSON UI, bindings `#item_durability_*` em `hotbar_items`), provado nos arquivos de FPS Optimizer e ZN; implementado em `pack/ui/` (nao testado em jogo). Ver docs/REFERENCIAS_ANALISE.md. O restante abaixo (fome, luz, combustivel) continua valido.**

Conclusao anterior (parcialmente corrigida): nada disto e possivel so com Resource Pack. JSON UI (resource pack) nao le durabilidade, fome, luz nem combustivel de um item. O caminho real e um **complemento separado** (Behavior Pack + Script API `@minecraft/server`, texto em actionbar), nunca dentro do pacote grafico. Nada foi implementado nesta versao (prioridade: regressoes). Fontes consultadas: documentacao do Script API (jaylydev scriptapi-docs v26.x, Microsoft Learn). Nao testado na 1.26.71.1; versao exata do modulo a confirmar no manifest do complemento.

| Funcao | RP | Behavior Pack + Script API | Dado confiavel? | Observacao / risco |
|---|---|---|---|---|
| Durabilidade % (mao) | nao | sim | sim: `ItemDurabilityComponent.damage` e `maxDurability` | A doc diz que o componente "so se aplica a itens data-driven"; confirmar em jogo com ferramentas vanilla. |
| Durabilidade armadura/escudo | nao | provavel | sim, via `EntityEquippableComponent.getEquipment(slot)` + durabilidade | Mesmo ressalva acima. |
| Fome x saturacao | nao | parcial | `ItemFoodComponent.nutrition` e `saturationModifier` (saturacao = nutricao x modificador x 2 pela doc) | Mesma ressalva "data-driven"; comida vanilla a confirmar. |
| Nivel de luz do item | nao | **nao encontrado** | nao | Nao achei API que leia emissao de luz de bloco/item. Tabela fixa seria dado nao verificado para 1.26.71.1: nao inventar. Sem overlay no mundo (proibido). |
| Combustivel / tempo de queima | nao | **nao encontrado** | nao | Idem: sem componente de leitura de combustivel no Script API listado. "Balde de lava = 100 itens" exigiria tabela propria, a validar contra a versao. |
| Exibicao | nao | actionbar/titulo discreto | - | Evita poluir a tela; sem JSON UI customizado. |

Arquitetura proposta: complemento **"Avalon Info"** (BP, scripts, UUIDs proprios, identidade propria), dependente de nada do pacote grafico. Primeira entrega viavel: durabilidade + comida. Luz e combustivel ficam bloqueados ate existir fonte verificavel (API ou tabela oficial da versao).
