# Inventário e combate — aplicação do conceito aprovado

## Comportamento

Inventário em três colunas, ícones detalhados de 36 itens centrais (demais itens conservam representação vetorial), prévia do personagem selecionado, busca de itens e receitas, ordenação sem alterar pilhas, seleção e detalhes de fabricação, filtros e indicação de materiais disponíveis/faltantes.

Arrastar, dividir pilhas, transferir, coletar, descartar, consumir, vestir e fabricar preservam os sinais existentes e a confirmação do servidor. Fabricação continua sendo uma solicitação por clique e informa o resultado real; não há durabilidade inventada ou consumo local antecipado.

Dois espaços de combate no total, incluindo o escudo: escudo + uma arma, ou duas armas. Equipar substitui o espaço escolhido. Teclas 1 e 2 respeitam os mesmos espaços; 3–6 e H não podem sacar armas guardadas somente na mochila. Equipamentos de cabeça, peito e costas são independentes. Perder, guardar ou descartar um equipamento o retira do conjunto ativo.

Segurar o botão direito mantém a defesa; soltar abaixa. Com escudo, a defesa tem prioridade sobre a mira de arma. Sem escudo, a mira continua normal. A guarda cai em menus e estados incompatíveis; com arco, a defesa cancela o uso das duas mãos antes de levantar o escudo. O antigo padrão do botão do meio é migrado; teclas personalizadas são preservadas.

## Referência de interação

Foi consultada a descrição oficial de escudo de Minecraft, que associa o botão direito à proteção frontal e à redução de movimento: https://www.minecraft.net/en-us/article/taking-inventory--shield . A interação foi adaptada às regras existentes deste jogo; não foram copiados recursos nem alterados os fatores de proteção do servidor.

## Limites e verificação

Os testes usam sessões fictícias ou desativam rede; não enviam credenciais. Verificações específicas: inventário/redesenho, interações com arrasto e quantidades, layout salvo, dois espaços de combate, integração inventário-personagem, conflitos de controles, guarda com o jogador real e medições de mãos nos dois personagens. As capturas são renderizadas pelo próprio Godot.

As correções das caixas abertas são uma alteração anterior e permanecem no projeto. Não houve publicação desta revisão nem alteração de protocolo ou implantação do servidor.

## Validação final das mãos (28/11/2026)

Empunhadura com dedos fechados nos cabos e indicador próprio para armas de fogo; punhos alinhados ao antebraço no escudo e nas ferramentas. As transições preservam o contato da mão direita com a arma, limitando a mudança de posição a 3 m/s (5 cm por quadro a 60 Hz). A orientação da mira é reaplicada após a suavização. A mão de apoio conserva sua animação própria durante a recarga.

Verificação em atacante e defensor, escudos tático e de madeira: carregar, defender, andar e transicionar; cinco armas de fogo (pistola, fuzil, submetralhadora, espingarda e sniper), com e sem escudo. O ensaio inclui os primeiros quadros das trocas, antes omitidos. Clava, faca de pedra e machado de pedra foram conferidos em repouso e golpe, em 480 quadros. As capturas foram inspecionadas para conferir dedos, contato, punhos e cotovelos.

Testes específicos: shield_pose_regression.gd, shield_melee_hands.gd, stance_hands.gd, shield_player.gd e shield_pose.gd. Defesa com eventos reais do botão direito, retorno da mão esquerda ao fuzil e redução de velocidade em guarda também verificados. A defesa não interrompe ações em andamento que ocupam ambas as mãos; a lança é guardada antes de erguer o escudo. Esta validação cobre os modelos e estados descritos, sem substituir conferência de novas animações ou modelos que sejam adicionados futuramente.
