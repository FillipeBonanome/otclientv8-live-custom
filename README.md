# Live Custom Client (OTClientV8)

Client do **Live Custom Server**, baseado no [OTClientV8](https://github.com/OTCv8/otclientv8). Tudo funciona como no OTClientV8 original, com janelas novas para os sistemas customizados do servidor, que normalmente aparecem como caixas de texto.

- Servidor: https://github.com/FillipeBonanome/Live-Custom-Server
- Protocolo: Tibia **8.60** (os arquivos estão em `data/things/860`)

## Como baixar e jogar

1. Baixe o repositório: botão **Code** > **Download ZIP** (ou `git clone https://github.com/FillipeBonanome/otclientv8-live-custom.git`) e descompacte.
2. Execute `otclient_dx.exe`. Se der problema de vídeo, use `otclient_gl.exe`. No Windows pode ser preciso instalar o [Visual C++ Redistributable](https://aka.ms/vs/16/release/vc_redist.x86.exe).
3. Na tela de login escolha **ANOTHER**, informe o IP e a porta do servidor (padrão `7171`) e a versão **860**.
4. Para atualizar, baixe o repositório de novo (ou `git pull`).

## O que tem de novo

Cada janela abre pelo comando do chat (o mesmo de antes) ou por um **botão novo na barra do lado direito**. O servidor continua mandando o texto de sempre, então o client padrão do Tibia segue funcionando; as janelas abaixo só existem neste client.

| Módulo | Comando / botão | O que mostra |
|---|---|---|
| `game_attributes` | `!attributes`, botão **Attributes** | Barras de vida, mana e experiência, e todos os atributos por seção, com busca, filtro de valores zerados e cores |
| `game_daily` | `!daily`, botão **Daily Contracts** | Um cartão por contrato, com monstro, progresso, recompensa e botão para trocar o monstro (com confirmação) |
| `game_spells` | `!spells`, botão **Spells** | Lista das magias da vocação, com busca, magias bloqueadas em vermelho e clique para abrir os detalhes |
| `game_spellinfo` | `!spell <nome>` | Descrição simples da magia, **o seu dano ou cura** calculado com os seus atributos e uma **árvore de glifos** (2 nós, o glifo que você usa fica verde e cada nó mostra o que muda) |
| `game_bestiary` | `!bestiary`, botão **Bestiary** | Lista dos monstros descobertos com nível e kills, e a ficha de cada um (vida, defesa, resistências e loot completo) |
| `game_vocations` e `game_vocationinfo` | `!vocations`, `!vocation <nome>`, botão **Vocations** | Lista de vocações com descrição, **gráfico de radar** (facilidade, dano single, dano em área, sobrevivência, mobilidade e suporte) e ficha com stats por level |
| `game_achievements` | botão **Achievements** | Conquistas por categoria e por vocação, com progresso, recompensas, filtros e as mais próximas de completar. Atualiza sozinha ao desbloquear |
| `game_titles` | botão **Titles** | Títulos por categoria (level, skills, kills, bosses e coleção), com progresso, bônus e botão para vestir (só dentro de protection zone) |
| `game_ranking` | `!rank`, botão **Ranking** | Rankings de level e de cada skill, e o de achievements, com pódio e o seu personagem destacado |
| `game_buffs` | `!buffs`, botão **Buffs** | Mini janela no painel direito com os buffs ativos e a contagem regressiva |
| `game_damagestats` | botão **Damage Statistics** | Mini janela no painel direito com dano causado e recebido **por elemento**, cura, DPS e botão de reset (a sessão zera ao relogar) |

As mini janelas (buffs e estatísticas de dano) funcionam como a de Skills: dá para arrastar, ancorar em outro painel e minimizar.

### Como funciona (para quem mexe no código)

- Os módulos ficam em `modules/game_*`. O `game_textwindow` entrega os textos do servidor ao módulo certo; se nenhum aceitar, abre a caixa de texto normal.
- Achievements, títulos, buffs e estatísticas de dano usam **extended opcode** (101, 102, 103 e 100). Por isso o `GameExtendedOpcode` está ligado em `modules/game_features/features.lua` e o servidor precisa dos scripts correspondentes (`data/creaturescripts/scripts/extendedopcode.lua`).
- O radar das vocações é desenhado em Lua (`modules/game_vocations/radar.lua`), que gera uma imagem PNG na hora.
- O servidor também filtra GMs e contas de staff dos rankings.

### Outros ajustes

- **vBot 4.8 (Attack Bot):** o campo CD de cada magia agora aceita **segundos** (valores de 1 a 99) além de milissegundos, o que corrige a rotação de magias que travava na primeira da lista.
- Ícones novos em `data/images/topbuttons/` para os botões acima.

---

# OTClientV8 (README original)

OTClientV8 is highly optimized, cross-platform tile based 2d game engine built with c++17, lua, physfs, OpenGL ES 2.0 and OpenAL.
It has been created as alternative client for game called [Tibia](https://tibia.com/), but now it's much more functional and powerful.
It works well even on 12 years old computers. In 2023 it reached 1 mln unique installations, including 250k android installations.

Supported platforms:
- Windows (min. Windows 7, requires https://aka.ms/vs/16/release/vc_redist.x86.exe)
- Android (min. 5.0)
- Linux
- Mac Os (requires https://www.xquartz.org/)

### Forum: [https://otland.net/forums/otclient.494/](https://otland.net/forums/otclient.494/)
### Discord: [https://discord.gg/feySup6](https://discord.gg/feySup6)
### Website: [http://otclient.ovh](http://otclient.ovh)
### Wiki: [https://github.com/OTCv8/otclientv8/wiki](https://github.com/OTCv8/otclientv8/wiki)

## Version for developers (sources)

In this repository, you can find clean, always up-to-date, ready to use version of OTClientv8. Most commits starting from version 3.0 are automated using GitHub Actions. If you want to help with development, please visit repository for developers - https://github.com/OTCv8/otcv8-dev

## FEATURES
- Rewritten and optimized rendering (60 fps on 11 years old computer)
- Better DirectX9 and DirectX11 support
- Adaptive rendering (automated graphics optimizations)
- Rewritten and optimized light rendering
- Rewritten path finding and auto walking
- Rewritten walking system with animations
- HTTP/HTTPS lua API with JSON support
- WebSocket lua API
- Auto updater with failsafe (recovery) mode
- New filesystem
- File encryption and compression
- Automatic diagnostic system
- Refreshed interface
- New crash and error handler
- New HTTP login protocol
- Ingame shop
- Updated hotkey manager
- Updated and optimized battle list
- Crosshair, floor fading, extra health/mana bars and panels
- Much more client options
- Removed a lot of useless and outdated things
- Advanced bot
- Linux version
- Full tibia 11.00 support
- Layouts
- New login server (with ingame account and character creation)
- Support for proxies to lower latency and protect against DDoS

### And hundreds of smaller features, optimizations and bug fixes!
### Check out [Wiki page](https://github.com/OTCv8/otclientv8/wiki) to see how activate and use new features

### Old tools, like updater and tutorials has been moved to: [OTCv8/otcv8-tools](https://github.com/OTCv8/otcv8-tools)
### There's github repo of tfs 1.3 with otclientv8 features: [OTCv8/otclientv8-tfs](https://github.com/OTCv8/forgottenserver)

## Quick Start for players

Download whole repository and run one of binary file. 

## Quick Start for server owners

Open `init.lua` and edit:

```
-- CONFIG
APP_NAME = "otclientv8" -- important, change it, it's name for config dir and files in appdata
APP_VERSION = 1337      -- client version for updater and login to indentify outdated client
DEFAULT_LAYOUT = "retro"

-- If you don't use updater or other service, set it to updater = ""
Services = {
  website = "http://otclient.ovh", -- currently not used
  updater = "http://otclient.ovh/api/updater.php",
  news = "http://otclient.ovh/api/news.php",
  stats = "",
  crash = "http://otclient.ovh/api/crash.php",
  feedback = "http://otclient.ovh/api/feedback.php"
}

-- Servers accept http login url or ip:port:version
Servers = {
  OTClientV8 = "http://otclient.ovh/api/login.php",
  OTClientV8proxy = "http://otclient.ovh/api/login.php?proxy=1",
  OTClientV8classic = "otclient.ovh:7171:1099",
  OTClientV8cwithfeatures = "otclient.ovh:7171:1099:25:30:80:90",
}
ALLOW_CUSTOM_SERVERS = true -- if true it will show option ANOTHER on server list
-- CONFIG END
```

Also remember to add your sprite and data file to data/things

That's it, you're ready to use OTClientV8.

DirectX version requires 3 dlls: libEGL.dll libGLESv2.dll d3dcompiler_47.dll

If it can't start (missing dlls) then user need to install visual studio 2019 redistributable x86: https://aka.ms/vs/16/release/vc_redist.x86.exe
