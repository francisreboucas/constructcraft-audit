# Auditoria do modelo para o ConstructCraft

Um clique e o plugin acha erros comuns de modelagem e os marca nas plantas.
As peças com problema ficam em **vermelho** (erro no modelo) ou **laranja**
(aviso, um provável erro). Cada problema tem um anel no lugar e uma nota
numerada ao lado da planta, e uma legenda acima resume quantos são.

![Planta com os problemas marcados](docs/planta.png)

## Como usar

No painel **Auditoria**:

| Botão | O que faz |
|---|---|
| **Auditar modelo** | Verifica o modelo e marca o que achou. Os números das notas são os do relatório. Clique de novo depois de corrigir: as marcas antigas são substituídas. Ctrl+Z desfaz. |
| **Limpar marcações** | Apaga as notas, os anéis e a legenda e tira as cores. O modelo não muda. |

Para scripts e agentes, `model_audit__check` faz as mesmas verificações e
devolve os problemas como dados, sem mudar o modelo. Pode ser só um nível
(`level`) ou só algumas verificações (`only`).

## O que é verificado

| Verificação | Gravidade | O que procura |
|---|---|---|
| Paredes sobrepostas | erro | Duas paredes no mesmo nível ocupando o mesmo trecho, como uma parede desenhada duas vezes ou dois ambientes vizinhos com cada um a sua parede na divisa. |
| Parede não encontra a outra | aviso | A ponta de uma parede que para a poucos centímetros de outra sem encostar. |
| Parede muito curta | aviso | Paredes de poucos centímetros, sobras de um clique errado. |
| Ambiente sem fechamento | erro | Um ambiente sem área porque as paredes em volta não fecham. |
| Ambientes repetidos | erro | Dois ambientes no mesmo espaço. |
| Número de ambiente repetido | aviso | Dois ambientes com o mesmo número. |
| Portas ou janelas sobrepostas | erro | Duas aberturas no mesmo vão da mesma parede. |
| Abertura fora da parede | erro | Uma porta ou janela que passa da ponta da parede, o que acontece depois de encurtar a parede ou mover a abertura. |
| Abertura mais alta que a parede | erro | Uma porta ou janela que vai acima do topo da parede. |
| Elemento duplicado | erro | Peças, pilares, vigas, tubos ou eletrodutos iguais, no mesmo lugar e na mesma posição. |
| Tubo ou eletroduto quase ligado | aviso | A ponta de um tubo que para a poucos centímetros de outro tubo ou de uma peça. |
| Peça não ligada | aviso | Uma louça com conectores sem tubo ligado, quando há rede daquele tipo (esgoto, água fria…) desenhada no mesmo nível. |

Ao comparar, o plugin olha cada nível e cada opção de projeto separadamente
e ignora o que está demolido. Assim, uma parede nova no lugar de uma demolida
não é marcada.

## Configurações

| Configuração | Padrão | O que muda |
|---|---|---|
| **Folga máxima** | 0,30 m | Até essa distância, uma parede ou um tubo que não encosta é marcado. Mais longe, a ponta é tratada como livre de propósito. |
| **Parede muito curta** | 0,10 m | Paredes mais curtas que isso são marcadas. |
| **Verificar tubos e peças** | ligado | Desligado, a auditoria não olha as redes. |

## Limites

- Paredes curvas não entram na verificação de sobreposição.
- As tomadas e luminárias do modelo padrão não têm conectores, então não
  entram em "Peça não ligada".
- A auditoria acha erros comuns de modelagem. O que ela não marca não está
  necessariamente certo.

## Desenvolvimento

```sh
ccad plugins test .                    # os testes
ccad --plugins . lua examples/demo.lua # a casa da imagem, com seis problemas
```

Licença: GPL-3.0.
