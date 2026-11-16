# Syn_Sit

Sistema de assentos para FiveM, com cadastro de modelos e locais, editor administrativo e integração com o PR Bridge.

Projeto original: [SynCity](https://syncity.tebex.io/).

Versão atual: **1.0.3**. Repositório: [Framework-Forge/Syn_Sit](https://github.com/Framework-Forge/Syn_Sit).

## Instalação

Mantenha o nome da pasta como `Syn_Sit`. O recurso depende do `pr_bridge`, que deve iniciar antes dele:

```cfg
ensure pr_bridge
ensure Syn_Sit
```

Autorize o grupo administrativo no servidor:

```cfg
add_ace group.admin synsit.admin allow
```

A permissão `command.synsitadmin` também é aceita. Jogadores não precisam de permissão administrativa para usar os assentos.

## Gerenciador

Abra `/synsitadmin`. Na base Forge Core com a integração administrativa, também pode acessar por **Alt+7 → Gerenciador de assentos · Syn_Sit**.

- **Configurações padrão:** interações, câmera, postura, teclas, textos e áreas.
- **Modelos de props:** cadastro por laser ou nome/hash, com posições reutilizadas nas instâncias do modelo.
- **Assentos por local:** cadastro por raio automático ou polígono, com posições específicas do mapa.

Os menus, formulários, prévias de props, laser, gizmo e câmera usam o PR Bridge. O Syn_Sit não possui uma página HTML própria.

### Cadastrar e editar

1. Selecione um prop pelo laser ou informe seu nome/hash. Para locais sem prop selecionável, use um assento por local.
2. Escolha as animações desejadas e inicie o posicionamento.
3. Posicione e gire o NPC animado com o gizmo. **Enter** confirma; **Backspace** descarta a animação atual.
4. **F6** encerra a sequência e salva as animações confirmadas; **Esc** cancela a calibração. O contador informa quantas foram confirmadas e descartadas. A tecla de encerramento pode ser remapeada pelo keybind.

Cada modelo ou local pode ter várias posições, cada uma com seu próprio conjunto de animações. É possível renomear posições, editar uma animação ou várias em sequência e excluir animações, posições ou o registro inteiro. Os locais e suas posições oferecem teleporte administrativo.

O catálogo e as opções dos jogadores oferecem animações por dicionário/clip. Cenários antigos permanecem nos dados, mas ficam ocultos. Posições que contêm somente cenários precisam receber uma animação por dicionário para oferecer interação.

As alterações salvas são sincronizadas com os clientes sem reiniciar o recurso. Durante a edição, o prop original do mapa não é movido nem excluído.

## Interações e câmera

Em **Configurações padrão → Interações**, escolha Target ou Interact e ajuste:

- Distância para mostrar o ponto e distância para interagir.
- Bloqueio através de paredes e obstáculos.
- Bloqueio de assentos ocupados por jogadores ou NPCs sentados.

Para corrigir o marcador de uma cadeira, abra **registro → posições de sentar → posição → Ponto de interação desta posição**. O ajuste pode ser feito com o gizmo ou por X/Y/Z, sem alterar a pose.

Ao sentar, o jogador se aproxima do assento antes do alinhamento final e da animação. A câmera acompanha a cabeça e permite olhar em 360° na horizontal. A altura padrão é de **0,65 m acima da cabeça**, ajustável de 0,20 a 2,00 m em **Configurações padrão → Câmera e postura**. As teclas de levantar, abrir o menu e recentralizar a câmera são configuráveis.

## Configuração e dados

- `data/seats.json`: modelos, locais, posições e animações.
- `data/settings.json`: teclas, textos, câmera e regras de interação.
- `locales/`: português brasileiro, inglês americano e espanhol; o idioma é selecionado pelo locale do PR Bridge.

O gerenciador salva os dados no servidor e mantém a versão anterior em arquivos `.bak`. Esses backups locais são ignorados pelo Git. Nomes, textos e posições personalizados ficam nos JSONs.

O arquivo `config.lua` indica os caminhos da configuração atual. Os arquivos legados `customize_seats.lua`, `polyseats.lua` e `client/debug.lua` não são carregados pelo manifesto; a configuração atual é feita pelo gerenciador e pelos JSONs.

Modelos precisam estar disponíveis no jogo para oferecer interação. Geometrias incorporadas ao MLO podem exigir cadastro por local. Ao substituir um mapa, revise os locais cadastrados e seus pontos de interação.

## Integração administrativa

Para abrir o gerenciador como submenu de outro recurso:

```lua
exports['Syn_Sit']:OpenAdminMenu('id_do_menu_pai', 'recurso_do_menu_pai')
```

O contexto do gerenciador é `synsit:root`. O retorno ao menu pai é realizado pelo PR Bridge; a autorização administrativa continua sendo verificada no servidor.

## Atualizações

`server/version.lua` usa a verificação de versão do PR Bridge, somente no servidor, após a inicialização do recurso. A versão instalada é lida do campo `version` no `fxmanifest.lua` e comparada com a última release estável do repositório. O aviso aparece no console; não há download ou instalação automática.

Ao publicar, use uma tag como `v1.0.3` e anexe o arquivo compactado à release. Nas próximas versões, atualize o campo `version` do manifesto e publique uma release estável com a tag correspondente.
