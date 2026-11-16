# Source of truth for UI translations. Run `python3 scripts/localizations.py` after adding L("...") keys:
# it lists missing keys, checks format specifiers, and regenerates Support/Localization/*.lproj.
import os, re, subprocess
ROOT = os.path.expanduser("~/Documents/devmon")

HOW_EN = ("Nothing is deleted outright: everything goes to the Trash, and the space only comes back when you empty it. "
          "pnpm, Homebrew and simulators use the tool's own cleanup command. "
          "Items of open apps, running emulators and repos with a running process are never pre-selected. "
          "Projects are pre-selected only after 30 days without a commit or checkout. "
          "Right-click an item to never suggest it again.")
HOW_PT = ("Nada é apagado direto: tudo vai para a Lixeira, e o espaço só volta quando você esvazia. "
          "pnpm, Homebrew e simuladores usam o comando de limpeza da própria ferramenta. "
          "Itens de apps abertos, emuladores ligados e repos com processo rodando não vêm marcados. "
          "Projetos só vêm marcados depois de 30 dias sem commit ou checkout. "
          "Clique com o botão direito num item para nunca mais sugerir.")
HOW_ES = ("Nada se borra directamente: todo va a la Papelera, y el espacio solo vuelve cuando la vacías. "
          "pnpm, Homebrew y los simuladores usan el comando de limpieza de la propia herramienta. "
          "Los elementos de apps abiertas, emuladores encendidos y repos con un proceso en marcha nunca vienen marcados. "
          "Los proyectos solo vienen marcados tras 30 días sin commit ni checkout. "
          "Haz clic derecho en un elemento para no volver a sugerirlo.")

# key: (pt-BR, es)
T = {
"%@ (downloaded updates)": ("%@ (atualizações baixadas)", "%@ (actualizaciones descargadas)"),
"%@ found · %@ free on disk": ("%@ encontrados · %@ livres no disco", "%@ encontrados · %@ libres en el disco"),
"%@ free": ("%@ livres", "%@ libres"),
"%@ free. Dev caches add up to %@.": ("%@ livres. Caches de dev somam %@.", "%@ libres. Las cachés de desarrollo suman %@."),
"%@ moved to the Trash. The space comes back when you empty the Trash.": ("%@ movidos para a Lixeira. O espaço volta ao esvaziar a Lixeira.", "%@ movidos a la Papelera. El espacio vuelve al vaciar la Papelera."),
"%@ of %@": ("%@ de %@", "%@ de %@"),
"%@ of safe items already selected": ("%@ de itens seguros já marcados", "%@ de elementos seguros ya marcados"),
"%@ quit.": ("%@ encerrado.", "%@ cerrado."),
"%@ uses %@.": ("%@ usa %@.", "%@ usa %@."),
"%@ · up %@": ("%@ · ativo há %@", "%@ · activo hace %@"),
"%ld cycles": ("%ld ciclos", "%ld ciclos"),
"%ld days ago": ("há %ld dias", "hace %ld días"),
"%ld folders · keeps the newest version": ("%ld pastas · mantém a versão mais recente", "%ld carpetas · conserva la versión más reciente"),
"%ld from runtimes that no longer exist": ("%ld de runtimes que não existem mais", "%ld de runtimes que ya no existen"),
"%ld items could not be moved": ("%ld itens não puderam ser movidos", "%ld elementos no se pudieron mover"),
"%ld older than 90 days · they hold dSYMs of shipped builds": ("%ld com mais de 90 dias · guardam dSYMs de versões publicadas", "%ld de más de 90 días · guardan dSYMs de versiones publicadas"),
"%ld performance · %ld efficiency": ("%ld desempenho · %ld eficiência", "%ld rendimiento · %ld eficiencia"),
"%ld proc": ("%ld proc", "%ld proc"),
"%ld processes": ("%ld processos", "%ld procesos"),
"%ld projects · rebuilt on the next build": ("%ld projetos · recompila no próximo build", "%ld proyectos · se recompila en el próximo build"),
"%ld transform caches": ("%ld caches de transformação", "%ld cachés de transformación"),
"%ld unused for over 60 days · deletes the apps and data in each": ("%ld sem uso há mais de 60 dias · apaga apps e dados de cada um", "%ld sin uso hace más de 60 días · borra las apps y datos de cada uno"),
"%ld versions · keeps the newest": ("%ld versões · mantém a mais recente", "%ld versiones · conserva la más reciente"),
"+%ld smaller": ("+%ld menores", "+%ld más pequeños"),
"100%% = 1 core. Bar = share of all %ld cores.": ("100%% = 1 núcleo. Barra = parte dos %ld núcleos.", "100%% = 1 núcleo. Barra = parte de los %ld núcleos."),
"All": ("Todos", "Todos"),
"×%ld ports": ("×%ld portas", "×%ld puertos"),
"%@, %ld ports": ("%@, %ld portas", "%@, %ld puertos"),
"expanded": ("expandido", "expandido"),
"collapsed": ("recolhido", "contraído"),
"System and apps · %ld": ("Sistema e apps · %ld", "Sistema y apps · %ld"),
"No dev ports listening": ("Nenhuma porta de dev em escuta", "Ningún puerto de desarrollo en escucha"),
"Exposed to the network": ("Exposta à rede", "Expuesto a la red"),
"Listening on all network interfaces, so other devices on your network can reach it": ("Ouvindo em todas as interfaces de rede: outros dispositivos da sua rede conseguem acessar", "Escuchando en todas las interfaces de red: otros dispositivos de tu red pueden acceder"),
"Show each port": ("Ver cada porta", "Ver cada puerto"),
"Android Emulator": ("Emulador Android", "Emulador Android"),
"Android SDK cache": ("Cache do Android SDK", "Caché del Android SDK"),
"App caches and logs": ("Caches de apps e logs", "Cachés de apps y logs"),
"Apps": ("Apps", "Apps"),
"Automatic": ("Automático", "Automático"),
"Bar = share of the %@ of RAM. Red above 25%%.": ("Barra = parte dos %@ de RAM. Vermelho acima de 25%%.", "Barra = parte de los %@ de RAM. Rojo por encima del 25%%."),
"Cache": ("Cache", "Caché"),
"Caches of closed apps, and logs. Open apps are left out.": ("Caches de apps fechados e logs. Apps abertos ficam de fora.", "Cachés de apps cerradas y logs. Las apps abiertas quedan fuera."),
"Cancel": ("Cancelar", "Cancelar"),
"Clean %@": ("Limpar %@", "Limpiar %@"),
"Clean only this": ("Limpar só este", "Limpiar solo este"),
"Cleaning…": ("Limpando…", "Limpiando…"),
"Cleanup": ("Limpeza", "Limpieza"),
"Compact": ("Compacto", "Compacto"),
"Compressed": ("Comprimida", "Comprimida"),
"Confirm": ("Confirmar", "Confirmar"),
"Confirm: %ld items to the Trash": ("Confirmar: %ld itens para a Lixeira", "Confirmar: %ld elementos a la Papelera"),
"Copied": ("Copiado", "Copiado"),
"Copy diagnostics": ("Copiar diagnóstico", "Copiar diagnóstico"),
"Cores": ("Núcleos", "Núcleos"),
"Couldn't empty the Trash: %@": ("Não consegui esvaziar a Lixeira: %@", "No se pudo vaciar la Papelera: %@"),
"Disk": ("Disco", "Disco"),
"Disk almost full": ("Disco quase cheio", "Disco casi lleno"),
"Downloaded again on the next install.": ("Baixado de novo no próximo install.", "Se descarga de nuevo en el próximo install."),
"Empty Trash": ("Esvaziar Lixeira", "Vaciar Papelera"),
"Empty Trash (%@)": ("Esvaziar Lixeira (%@)", "Vaciar Papelera (%@)"),
"Emulator shut down. %@ freed.": ("Emulador desligado. %@ liberados.", "Emulador apagado. %@ liberados."),
"Emulators and images hold emulator data. Review first.": ("Emuladores e imagens guardam dados do emulador. Revise antes.", "Los emuladores e imágenes guardan datos del emulador. Revisa antes."),
"Energy": ("Energia", "Energía"),
"Energy impact as measured by macOS.": ("Impacto de energia medido pelo macOS.", "Impacto energético medido por macOS."),
"Failed": ("Falhou", "Falló"),
"Failed: %@": ("Falhou: %@", "Falló: %@"),
"Force": ("Forçar", "Forzar"),
"Full": ("Completo", "Completo"),
"Gradle: dependencies": ("Gradle: dependências", "Gradle: dependencias"),
"Gradle: old versions": ("Gradle: versões antigas", "Gradle: versiones antiguas"),
"Graphite": ("Grafite", "Grafito"),
"HOW_IT_WORKS": (HOW_PT, HOW_ES),
"Homebrew downloads": ("downloads do Homebrew", "descargas de Homebrew"),
"How it works": ("Como funciona", "Cómo funciona"),
"Image %@ %@": ("Imagem %@ %@", "Imagen %@ %@"),
"Keep awake": ("Manter acordado", "Mantener despierto"),
"L": ("E", "I"),
"Language": ("Idioma", "Idioma"),
"Large downloads": ("Downloads grandes", "Descargas grandes"),
"Large files and old installers. Never pre-selected.": ("Arquivos grandes e instaladores antigos. Nunca vêm marcados.", "Archivos grandes e instaladores antiguos. Nunca vienen marcados."),
"Light": ("Claro", "Claro"),
"Logs": ("Logs", "Logs"),
"Looking for what can be cleaned…": ("Procurando o que dá para limpar…", "Buscando qué se puede limpiar…"),
"Mac is heating up": ("Mac esquentando", "El Mac se está calentando"),
"Measuring folders…": ("Medindo pastas…", "Midiendo carpetas…"),
"Measuring…": ("Medindo…", "Midiendo…"),
"Memory": ("Memória", "Memoria"),
"Memory under pressure": ("Memória sob pressão", "Memoria bajo presión"),
"Metro and Jest (temp)": ("Metro e Jest (temp)", "Metro y Jest (temp)"),
"Midnight": ("Meia-noite", "Medianoche"),
"Moss": ("Musgo", "Musgo"),
"Most memory": ("Mais memória", "Más memoria"),
"Never suggest this item": ("Nunca sugerir este item", "No volver a sugerir este elemento"),
"No listening ports": ("Nenhuma porta em escuta", "Ningún puerto en escucha"),
"No orphan processes": ("Nenhum processo órfão", "Ningún proceso huérfano"),
"No process found": ("Nenhum processo encontrado", "No se encontró ningún proceso"),
"No project processes running": ("Nenhum processo de projeto rodando", "Ningún proceso de proyecto en marcha"),
"No simulator or emulator running": ("Nenhum simulador ou emulador ligado", "Ningún simulador o emulador encendido"),
"Node headers for native modules": ("headers do Node para módulos nativos", "headers de Node para módulos nativos"),
"Nothing to clean": ("Nada para limpar", "Nada que limpiar"),
"Nothing to clean.": ("Nada para limpar.", "Nada que limpiar."),
"Old %@ DeviceSupport": ("%@ DeviceSupport antigos", "%@ DeviceSupport antiguos"),
"Old archives": ("Archives antigos", "Archives antiguos"),
"Open at login": ("Abrir no login", "Abrir al iniciar sesión"),
"Open cleanup": ("Ver limpeza", "Ver limpieza"),
"Open cleanup…": ("Abrir limpeza…", "Abrir limpieza…"),
"Out of memory": ("Memória esgotada", "Memoria agotada"),
"Packages and builds": ("Pacotes e builds", "Paquetes y builds"),
"Permanently deletes everything in the Trash, not only what DevMon moved.": ("Apaga de vez tudo o que está na Lixeira, não só o que o DevMon moveu.", "Borra para siempre todo lo que hay en la Papelera, no solo lo que movió DevMon."),
"Playwright MCP browsers": ("Navegadores do Playwright MCP", "Navegadores de Playwright MCP"),
"Playwright browsers": ("Navegadores do Playwright", "Navegadores de Playwright"),
"Preventing sleep: %@": ("Impedem o sono: %@", "Impiden el reposo: %@"),
"Process name": ("Nome do processo", "Nombre del proceso"),
"Processes": ("Processos", "Procesos"),
"Projects": ("Projetos", "Proyectos"),
"Quit": ("Encerrar", "Cerrar"),
"Quit %@": ("Encerrar %@", "Cerrar %@"),
"Quit %@ (%ld processes)?": ("Encerrar %@ (%ld processos)?", "¿Cerrar %@ (%ld procesos)?"),
"Quit %@ (pid %d)?": ("Encerrar %@ (pid %d)?", "¿Cerrar %@ (pid %d)?"),
"Quit %@?": ("Encerrar %@?", "¿Cerrar %@?"),
"Quit DevMon": ("Sair do DevMon", "Salir de DevMon"),
"Quit all": ("Encerrar todos", "Cerrar todos"),
"Quit everything in %@?": ("Encerrar tudo de %@?", "¿Cerrar todo en %@?"),
"R": ("D", "D"),
"Rebuilt on the next build or when a device connects.": ("Recriado sozinho no próximo build ou ao conectar um aparelho.", "Se recrea en el próximo build o al conectar un dispositivo."),
"Rescan": ("Reescanear", "Volver a escanear"),
"Search processes (⌥M)": ("Buscar processo (⌥M)", "Buscar proceso (⌥M)"),
"Show all (+%ld)": ("Mostrar todas (+%ld)", "Mostrar todos (+%ld)"),
"Show each process": ("Ver cada processo", "Ver cada proceso"),
"Show in Finder": ("Mostrar no Finder", "Mostrar en Finder"),
"Show less": ("Mostrar menos", "Mostrar menos"),
"Shut down": ("Desligar", "Apagar"),
"Shut down emulator": ("Desligar emulador", "Apagar emulador"),
"Simulator caches": ("Caches de simulador", "Cachés del simulador"),
"Stale projects": ("Projetos parados", "Proyectos inactivos"),
"Standard": ("Padrão", "Estándar"),
"Stop": ("Parar", "Detener"),
"Suggest ignored items again": ("Voltar a sugerir itens ignorados", "Volver a sugerir elementos ignorados"),
"Swap %@. %@ uses %@.": ("Swap %@. %@ usa %@.", "Swap %@. %@ usa %@."),
"Swap %@. Emulator %@ uses %@.": ("Swap %@. Emulador %@ usa %@.", "Swap %@. El emulador %@ usa %@."),
"System": ("Sistema", "Sistema"),
"Theme": ("Tema", "Tema"),
"Text size": ("Tamanho do texto", "Tamaño del texto"),
"Small": ("Pequeno", "Pequeño"),
"Default": ("Padrão", "Predeterminado"),
"Large": ("Grande", "Grande"),
"Extra large": ("Extra grande", "Extra grande"),
"Tool cleanup ran on %@ of caches.": ("A limpeza das ferramentas rodou em %@ de caches.", "La limpieza de las herramientas se ejecutó sobre %@ de cachés."),
"Trash emptied.": ("Lixeira esvaziada.", "Papelera vaciada."),
"Unavailable simulators": ("Simuladores indisponíveis", "Simuladores no disponibles"),
"Unused simulators": ("Simuladores parados", "Simuladores sin uso"),
"View": ("Visualização", "Vista"),
"Wired": ("Fixa", "Fija"),
"Xcode Previews": ("Previews do Xcode", "Previews de Xcode"),
"Xcode and iOS": ("Xcode e iOS", "Xcode e iOS"),
"Xcode open": ("Xcode aberto", "Xcode abierto"),
"app logs and crash reports": ("logs de apps e crash reports", "logs de apps e informes de fallos"),
"app open": ("app aberto", "app abierta"),
"cache · the app rebuilds it on launch": ("cache · o app recria ao abrir", "caché · la app la recrea al abrir"),
"case": ("caixa", "estuche"),
"charging": ("carregando", "cargando"),
"cleanup": ("limpeza", "limpieza"),
"downloaded %@": ("baixado %@", "descargado %@"),
"downloaded Python packages": ("pacotes Python baixados", "paquetes de Python descargados"),
"downloaded crates": ("crates baixados", "crates descargados"),
"downloaded pods; pod install fetches them again": ("pods baixados; o pod install baixa de novo", "pods descargados; pod install los descarga de nuevo"),
"downloads and old versions (brew cleanup)": ("downloads e versões antigas (brew cleanup)", "descargas y versiones antiguas (brew cleanup)"),
"dyld and shaders, rebuilt on launch": ("dyld e shaders, recriados ao abrir", "dyld y shaders, se recrean al abrir"),
"emulators": ("emuladores", "emuladores"),
"failing": ("falhando", "fallando"),
"folder deleted · %@ ago": ("pasta removida · há %@", "carpeta borrada · hace %@"),
"free": ("livre", "libre"),
"health %ld%%": ("saúde %ld%%", "salud %ld%%"),
"high": ("alto", "alto"),
"idle for %ld days": ("parado há %ld dias", "inactivo hace %ld días"),
"installer": ("instalador", "instalador"),
"load": ("load", "carga"),
"low": ("baixo", "bajo"),
"macOS is throttling. %@ at %ld%% CPU.": ("macOS reduzindo desempenho. %@ em %ld%% de CPU.", "macOS está reduciendo el rendimiento. %@ al %ld%% de CPU."),
"medium": ("médio", "medio"),
"no AVD uses it · SDK Manager downloads it again": ("nenhum AVD usa · o SDK Manager baixa de novo", "ningún AVD la usa · SDK Manager la descarga de nuevo"),
"no parent, no port · %@ ago": ("sem pai, sem porta · há %@", "sin padre, sin puerto · hace %@"),
"node_modules, Pods and builds of repos with no recent commit. An install brings them back.": ("node_modules, Pods e builds de repos sem commit recente. Volta com um install.", "node_modules, Pods y builds de repos sin commits recientes. Vuelven con un install."),
"npx playwright install downloads them again": ("o npx playwright install baixa de novo", "npx playwright install los descarga de nuevo"),
"ok": ("ok", "ok"),
"orphans": ("órfãos", "huérfanos"),
"packages downloaded by Bun": ("pacotes baixados pelo Bun", "paquetes descargados por Bun"),
"packages downloaded by Yarn": ("pacotes baixados pelo Yarn", "paquetes descargados por Yarn"),
"packages downloaded by npm": ("pacotes baixados pelo npm", "paquetes descargados por npm"),
"plugged in": ("tomada", "enchufado"),
"ports": ("portas", "puertos"),
"process running": ("processo rodando", "proceso en marcha"),
"removes only packages no project uses (pnpm store prune)": ("remove só pacotes que nenhum projeto usa (pnpm store prune)", "elimina solo los paquetes que ningún proyecto usa (pnpm store prune)"),
"review": ("revisar", "revisar"),
"running": ("ligado", "encendido"),
"simulators used by SwiftUI Previews": ("simuladores de SwiftUI Previews", "simuladores de SwiftUI Previews"),
"temporary downloads": ("downloads temporários", "descargas temporales"),
"the next build downloads everything again (slow)": ("o próximo build baixa tudo de novo (lento)", "el próximo build descarga todo de nuevo (lento)"),
"today": ("hoje", "hoy"),
"tool command": ("comando da ferramenta", "comando de la herramienta"),
"touched today": ("mexido hoje", "tocado hoy"),
"used %@ · deletes the emulator's apps and data": ("usado %@ · apaga apps e dados do emulador", "usado %@ · borra las apps y datos del emulador"),
"used by AVD": ("em uso por AVD", "en uso por un AVD"),
"used by an AVD": ("usada por um AVD", "usada por un AVD"),
"yesterday": ("ontem", "ayer"),
"· critical": ("· crítico", "· crítico"),
"· hot": ("· quente", "· caliente"),
"· thermal ok": ("· térmico ok", "· térmico ok"),
"· warm": ("· morno", "· templado"),
"⌥M search and quit": ("⌥M busca e encerra", "⌥M busca y cierra"),
}

src = subprocess.run(["grep", "-rhoE", r'L\("([^"\\]|\\.)*"', ROOT + "/Sources/DevMon"], capture_output=True, text=True).stdout
keys = sorted({k[3:-1].replace("\\'", "'") for k in src.split("\n") if k})
missing = [k for k in keys if k not in T]
unused = [k for k in T if k not in keys]
print("missing:", missing)
print("unused:", unused)

def fmt_check(k, v):
    spec = lambda s: re.findall(r"%(?:%|@|ld|d)", s)
    a, b = spec(k), spec(v)
    if k != "HOW_IT_WORKS" and sorted(a) != sorted(b):
        print("FORMAT MISMATCH:", k, "->", v)

def esc(s): return s.replace("\\", "\\\\").replace('"', '\\"')

for code, idx in [("pt-BR", 0), ("es", 1)]:
    d = f"{ROOT}/Support/Localization/{code}.lproj"
    os.makedirs(d, exist_ok=True)
    with open(d + "/Localizable.strings", "w") as f:
        f.write("/* Keys are the English UI text. Generated alongside the Swift sources. */\n")
        for k in keys:
            v = T[k][idx]
            fmt_check(k, v)
            f.write(f'"{esc(k)}" = "{esc(v)}";\n')
d = f"{ROOT}/Support/Localization/en.lproj"
os.makedirs(d, exist_ok=True)
with open(d + "/Localizable.strings", "w") as f:
    f.write("/* English falls back to the key itself; only symbolic keys need an entry. */\n")
    f.write(f'"HOW_IT_WORKS" = "{esc(HOW_EN)}";\n')
print(len(keys), "keys written")
