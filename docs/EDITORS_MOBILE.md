# Editores no celular

Esta fork mantém os editores nativos também em builds Android.

## Como abrir

No menu principal, entre em **Opções → OPEN EDITORS**. O item aparece em todos
os builds não-web, incluindo Android. O atalho de teclado do debug menu continua
disponível apenas no desktop, mas o botão das configurações funciona no celular.

O menu de editores usa uma lista tocável e botão de voltar grande. Os editores
disponíveis são:

- Chart Editor
- Animation Editor
- Stage Editor
- Character Editor

## Ajustes touch

Ao abrir qualquer editor baseado em HaxeUI, a engine aplica um stylesheet
compartilhado com alvos de toque maiores (mínimo de 44 px), fontes maiores e
painéis com mais espaçamento. Cada editor também recebe um botão de voltar que
chama o próprio fluxo de saída, preservando avisos de alterações não salvas.

## Character Editor

O Character Editor é nativo (não depende de mods). No Android, o JSON do
personagem é salvo no save da engine em `character-editor`, sem gravar diretamente
em `mods/`. Para importar no celular, use o campo de JSON ou informe um ID já
presente no cache da engine. No desktop, também há seleção de arquivo.

## Build

As flags `FEATURE_ANIMATION_EDITOR`, `FEATURE_CHART_EDITOR`,
`FEATURE_STAGE_EDITOR` e `FEATURE_CHARACTER_EDITOR` são ativadas em Android e
desktop. Apenas builds web continuam sem os editores, pois seus diálogos de
arquivo dependem de sistema de arquivos.
