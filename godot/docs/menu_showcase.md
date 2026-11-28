# Menu Campo de Fogo — vitrine 3D

O hub foi redesenhado com base no conceito aprovado: preto/carvão e âmbar, navegação com ícones à esquerda, perfil e ranking à direita, marca e saldo no topo e personagem real no centro.

## Interação

- Arraste na área central para girar o personagem continuamente em 360°.
- Com essa área em foco, use ← / → para girar e Home para centralizar.
- O modelo é o selecionado no Cofre, com as roupas e a skin de fuzil da conta. Usa a postura tática e o ciclo de animação existentes, sem alterar gameplay.
- Os botões preservam os callbacks existentes. Patentes podem ser abertas no perfil; o ranking começa compacto e oferece a lista completa.
- Em janela estreita, o conteúdo usa rolagem e a prévia acompanha o fluxo da página.

## Arquivos

- `scripts/menu.gd`: layout e estilos do hub; navegação existente.
- `scripts/ui/menu_stage.gd`: SubViewport isolado, câmera, iluminação, avatar, arma, sombra de contato e giro.
- `scripts/ui/menu_icons.gd`: ícones vetoriais gerados localmente, com espessura consistente.
- `assets/ui/menu/hangar.png`: cenário estático gerado com a ferramenta integrada de imagens. Só o cenário é imagem; personagem e arma são modelos 3D animados.

Direção usada para o cenário: hangar militar vazio, sem pessoas, armas, texto ou interface, paredes metálicas escuras, vigas industriais, luz ambiente âmbar pelas janelas e espaço central livre para o personagem.

## Verificação

Godot 4.7.2 / Compatibility / Windows:

```
Godot_v4.7.2-stable_win64_console.exe --headless --path . --quit-after 1800 --script res://tests/menu_showcase.gd
Godot_v4.7.2-stable_win64_console.exe --headless --path . --quit-after 5000 --script res://tests/menu_flow_isolated.gd
```

`menu_showcase.gd`: sessão fictícia em memória, HTTP e polling substituídos; valida modelo selecionado, arma, animação em andamento, arrasto maior que uma volta completa, soltura dentro e fora da área, patentes, ranking, troca de modelo, clique real em configurações, limpeza do palco e dimensões de janela.

`menu_flow_isolated.gd`: executa o teste existente de login, configurações, entrada no treino e volta ao menu com rede substituída por respostas locais. O teste-base passou a aguardar `match_ready`, pois a partida já carrega de modo assíncrono. Não executar o teste-base diretamente com credenciais salvas para este trabalho.

O cenário foi importado e o menu foi capturado e inspecionado em execução com OpenGL na Intel UHD. A conexão real com o servidor não faz parte desta validação. Não houve publicação nem mudanças no servidor.
