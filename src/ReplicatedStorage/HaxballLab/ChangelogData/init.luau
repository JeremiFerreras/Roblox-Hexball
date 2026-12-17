-- Historial de novedades que se muestra en el juego (botón de bloc de notas de Configuración).
-- La versión más nueva va primero. Para publicar una nueva, agrega un bloque arriba de la lista
-- y actualiza `current`. Usa solo letras con tilde y signos básicos: nada de emojis ni símbolos raros.
local ChangelogData = {}

ChangelogData.current = "0.23.0"

ChangelogData.releases = {
	{
		version = "0.23.0",
		date = "17 dic 2026",
		title = "Tu jugador en el perfil",
		summary = "Perfil a pantalla completa con tu personaje en 3D.",
		sections = {
			{
				name = "Novedades",
				items = {
					"El perfil ahora es una pantalla completa con dos pestañas: Atributos y Mapas. Se cierra con la X.",
					"Tu personaje de Roblox aparece en 3D y hace un gesto al azar al abrir. Arrástralo para girarlo y tócalo para ver otro.",
					"Junto a cada estadística se ve lo que cambió en tu último partido.",
				},
			},
		},
	},
	{
		version = "0.22.0",
		date = "16 dic 2026",
		title = "Perfiles de jugador",
		summary = "Mira tus estadísticas y las de los demás desde el lobby.",
		sections = {
			{
				name = "Novedades",
				items = {
					"Botón PERFIL en el lobby: estadísticas, país, mapa de actividad y mapa de goles.",
					"Toca dos veces el disco de otro jugador para ver su perfil.",
					"Puedes darle un Me gusta a cada perfil.",
				},
			},
		},
	},
	{
		version = "0.21.4",
		date = "15 dic 2026",
		title = "Sonido en los botones y menús más ordenados",
		summary = "Los menús suenan mejor y se ven más ordenados. Además, este historial ya vive dentro del juego.",
		sections = {
			{
				name = "Novedades",
				items = {
					"Nuevo botón de bloc de notas en Configuración: aquí puedes leer todas las novedades del juego.",
				},
			},
			{
				name = "Sonido",
				items = {
					"Los botones del menú, de las salas, de los ajustes y de la tienda suenan al tocarlos.",
				},
			},
			{
				name = "Mejoras",
				items = {
					"Los controles del partido y del lobby ya no quedan debajo de la barra de arriba de Roblox.",
					"Monedas, tienda y ajustes quedan alineados en una sola barra.",
					"Salir, ajustes y estilo de juego quedan alineados.",
					"Los controles de Configuración crecen un poco cuando los tocas o les pasas el mouse.",
				},
			},
			{
				name = "Arreglos",
				items = {
					"Se corrigió un problema que podía impedir que cargara la pantalla del partido.",
				},
			},
		},
	},
	{
		version = "0.21.3",
		date = "15 dic 2026",
		title = "Todos los discos se ven fluidos y los bots tienen personalidad",
		summary = "Rivales y compañeros se mueven con la misma suavidad que tu disco, y cada bot juega a su manera.",
		sections = {
			{
				name = "Mejoras",
				items = {
					"Ahora todos los discos se ven fluidos, no solo el tuyo: rivales y compañeros ya no esperan al servidor para moverse.",
					"Si la conexión de alguien se atrasa, su disco se dibuja de forma segura en vez de dar saltos.",
					"También funciona en el lobby.",
				},
			},
			{
				name = "Bots",
				items = {
					"Cada bot tiene su propio temperamento: ya no todos juegan igual.",
				},
			},
		},
	},
	{
		version = "0.21.2",
		date = "13-14 dic 2026",
		title = "Rebotes y patadas más fieles",
		summary = "Los golpes se ven tal como pasan.",
		sections = {
			{
				name = "Mejoras",
				items = {
					"Los rebotes y las patadas ya no se dibujan como una curva suave: se ven como el golpe seco que son.",
				},
			},
		},
	},
	{
		version = "0.21.1",
		date = "12-13 dic 2026",
		title = "Tu disco responde al instante",
		summary = "El retraso entre lo que haces y lo que ves casi desaparece.",
		sections = {
			{
				name = "Mejoras",
				items = {
					"Tu disco se mueve sin esperar la respuesta del servidor, así que el control se siente inmediato.",
					"Solo se adelanta cuando es seguro: ante la duda, el juego prefiere acertar a ir rápido.",
					"Tiene en cuenta tu estilo de juego.",
					"Si la conexión se estanca, el juego deja de fiarse de ella.",
					"Gasta menos recursos.",
				},
			},
		},
	},
	{
		version = "0.21.0",
		date = "12 dic 2026",
		title = "Estadísticas y controles a tu medida",
		summary = "Más datos al terminar cada partido y más control sobre cómo juegas.",
		sections = {
			{
				name = "Partido",
				items = {
					"Estadísticas finales al terminar cada partido.",
					"Panel de Tab: mantenlo apretado durante el partido para ver cómo va cada jugador.",
					"El arco de tiro ahora apunta al balón cuando lo tienes cerca, en vez de al rumbo de tu disco.",
				},
			},
			{
				name = "Controles",
				items = {
					"Puedes cambiar las teclas.",
					"Los controles táctiles del celular se pueden personalizar.",
					"Más pulido en los mandos.",
				},
			},
		},
	},
	{
		version = "0.20.0",
		date = "11 dic 2026",
		title = "Repeticiones de gol y Juego rápido",
		summary = "Los buenos goles se repiten como en la tele, y entrar a jugar es más fácil que nunca.",
		sections = {
			{
				name = "Partido",
				items = {
					"Repetición de gol: tras un buen gol, el partido se pausa y ves la jugada exacta, con barras negras y la cámara acercándose al remate.",
					"Es corta y sobria: unos segundos de carrera previa y cámara lenta suave.",
					"Solo se repiten los buenos goles: hasta 5 por partido y con pausa entre una y otra.",
					"Botón Saltar: si la mayoría de los jugadores lo vota, se corta para todos.",
				},
			},
			{
				name = "Salas",
				items = {
					"Juego rápido: un botón grande (tecla E) que te mete directo en la mejor sala, la que tiene más gente y equipos más parejos.",
					"Un botón cuadrado al lado para elegir sala tú mismo.",
					"Música en el lobby, sincronizada para todos.",
				},
			},
			{
				name = "Estilos",
				items = {
					"Todos los estilos juegan en la misma liga: ninguno regala ventajas.",
					"Retoques a Conductor, Firme, Recuperador y Distribuidor, y llega un estilo nuevo: Defensor.",
				},
			},
			{
				name = "Visual",
				items = {
					"Mapas de estadio aleatorios, con la paleta clásica y los colores de tu equipo.",
				},
			},
			{
				name = "Controles",
				items = {
					"Mandos: puedes moverte por todos los menús, y la tecla Y abre los ajustes.",
					"Tus ajustes se guardan y los recuperas al volver a entrar.",
					"Arco de dirección: un arco blanco que muestra hacia dónde se mueve tu disco. Lo activas o quitas en Configuración.",
				},
			},
			{
				name = "Mejoras",
				items = {
					"Puedes mostrar la versión del juego en Configuración; en el partido aparece discreta.",
				},
			},
		},
	},
	{
		version = "0.19.0",
		date = "10 dic 2026",
		title = "Estilos de juego",
		summary = "Ahora tu disco puede jugar a tu manera.",
		sections = {
			{
				name = "Novedades",
				items = {
					"Estilos de juego: rasgos permanentes con ventajas y desventajas equilibradas. Equipas uno a la vez y cambiar es gratis.",
					"Equilibrado es gratis y no cambia nada. Los demás se compran en la tienda con monedas.",
					"Distribuidor: pases más precisos.",
					"Conductor: mejores giros y frenadas.",
					"Rematador: tiros fuertes más potentes.",
					"Recuperador: llega antes a los balones sueltos.",
					"Firme: casi imposible de empujar.",
					"Solo tú ves el icono de tu estilo durante el partido. A los demás hay que notarlos jugando.",
					"Cada estilo tiene su icono y su color propios, y la tarjeta crece al pasar el mouse.",
				},
			},
			{
				name = "Controles",
				items = {
					"Opción para mostrar tu ping en Configuración.",
					"Joystick táctil más ágil: el centro sigue al dedo y gira con menos retraso.",
				},
			},
		},
	},
	{
		version = "0.18.0",
		date = "10 dic 2026",
		title = "Gestos, estatuas y puntos más justos",
		summary = "Más personalidad en el lobby y un reparto de puntos más justo.",
		sections = {
			{
				name = "Lobby",
				items = {
					"Gestos con 52 emojis sobre tu disco. Los que usas más se guardan como recientes.",
					"Estatuas de Ronaldo y Messi con la camiseta numerada de Portugal y Argentina.",
				},
			},
			{
				name = "Tienda",
				items = {
					"El escaparate muestra el estadio completo, con las dos porterías.",
					"Se queda seleccionado el último cosmético por el que pasaste el mouse.",
				},
			},
			{
				name = "Puntos",
				items = {
					"Perder el balón se castiga de forma más justa: solo cuenta si el rival se lo queda enseguida.",
					"Despejar y tirar no se castigan, y un desvío ya no cuenta como autogol.",
					"Tiro a puerta +8, despeje +5, conducir con el balón +7 y autogol -50.",
				},
			},
			{
				name = "Bots",
				items = {
					"Marcan de cerca sin pegarse al que lleva el balón: solo entran con motivo y luego esperan.",
					"Cuando el balón está junto a su portería lo sacan, sin empujarlo adentro con el cuerpo.",
					"Ya no se quedan atascados alrededor del balón.",
				},
			},
		},
	},
	{
		version = "0.17.0",
		date = "8-9 dic 2026",
		title = "El lobby pasa a 2D",
		summary = "Adiós al lobby 3D: ahora entras con tu disco a una sala hecha para jugar.",
		sections = {
			{
				name = "Lobby",
				items = {
					"El lobby es 2D y es la página de inicio: entras con tu disco a una sala compacta de suelo de madera.",
					"Cinta de correr de un solo sentido, con barandas y tope.",
					"Botón JUGAR discreto y verde, abajo al centro. Se activa con la tecla E.",
					"Los textos de bienvenida se desvanecen cuando te mueves.",
					"Panel de gestos con 50 emojis que aparecen sobre tu disco.",
					"Se quitan las placas de equipo y los adornos sueltos.",
				},
			},
			{
				name = "Bots",
				items = {
					"Deciden mejor, controlan mejor el balón y reaccionan con menos retraso.",
					"Los equipos con humanos se adaptan a cómo juegas y mantienen su forma.",
					"Defienden por zonas y se ven menos robóticos.",
					"Prefieren pasarle a un humano que se mueve y deja espacio libre.",
					"La ayuda contra escapadas ahora es sutil y depende de quién tiene el balón.",
					"Los bots salen con accesorios elegidos al azar.",
				},
			},
			{
				name = "Mejoras",
				items = {
					"Textos de la tienda y de los menús más naturales, con menos mayúsculas.",
					"Botones, páginas y paneles se mueven con animaciones más suaves.",
				},
			},
		},
	},
	{
		version = "0.16.0",
		date = "7-8 dic 2026",
		title = "Movimiento más fluido",
		summary = "El juego se ve mucho más suave, incluso con conexiones irregulares.",
		sections = {
			{
				name = "Mejoras",
				items = {
					"Todo el movimiento sigue una misma línea de tiempo de 60 cuadros por segundo, también la pelota.",
					"Si la conexión se atrasa, el movimiento se recupera sin frenarse en seco.",
					"Vuelven las colisiones con el ritmo clásico del juego.",
					"Opción de diagnóstico para ver cuánto tarda el servidor y cada cuadro de tu pantalla.",
				},
			},
			{
				name = "Lobby",
				items = {
					"La cámara pasa de una pantalla a otra con más suavidad.",
					"Actividades en la plaza: escalada, fuente, quioscos, rayuela, dianas y confeti.",
				},
			},
		},
	},
	{
		version = "0.15.0",
		date = "6 dic 2026",
		title = "Mandos y pulido general",
		summary = "Soporte para mando de consola, mejor ambiente y un juego que arranca más rápido.",
		sections = {
			{
				name = "Controles",
				items = {
					"Ya puedes jugar con mando de consola.",
					"Se quita el botón de reiniciar personaje. Para salir de un partido hay un control nuevo que pide confirmación y se esconde hasta que le pasas el mouse.",
				},
			},
			{
				name = "Partido",
				items = {
					"Los discos muy rápidos ya no atraviesan a otros, y si dos quedan encimados se separan solos.",
				},
			},
			{
				name = "Lobby",
				items = {
					"Iluminación cálida tipo película y una atmósfera suave de estadio.",
					"Gestos nativos de Roblox para tu avatar.",
					"Balón de práctica en 3D que puedes patear.",
					"Los jugadores que llegan se reparten por varias esquinas de la plaza.",
					"Objetos de la plaza con los que se puede chocar.",
					"El lobby y la sala de espera vuelven al Hub, y el descanso entre partidos usa la sala con la tabla de MVP.",
					"La demostración de bots deja de verse al abrir el juego, pero sigue en la tienda.",
				},
			},
			{
				name = "Mejoras",
				items = {
					"El juego abre más rápido: tienda, ajustes, buscador de salas y pantalla de partido se preparan solo cuando los abres.",
					"Menos consumo al dibujar la plaza, los discos, los cosméticos y los bots.",
					"Si un paquete llega tarde, la pelota ya no se congela.",
					"Si tu personaje muere durante un partido, se recupera.",
				},
			},
			{
				name = "Arreglos",
				items = {
					"Se arregló la vista previa de la tienda al cambiar de cosmético.",
				},
			},
		},
	},
	{
		version = "0.14.0",
		date = "5-6 dic 2026",
		title = "Nuevo look y celular en horizontal",
		summary = "Nueva pantalla de inicio, iconos propios y mejor soporte para celulares.",
		sections = {
			{
				name = "Controles",
				items = {
					"En celular el juego es solo horizontal, también el menú.",
					"En pantallas bajas el reloj va junto al marcador, no encima de la cancha.",
				},
			},
			{
				name = "Visual",
				items = {
					"El Hub se transforma en una plaza de estadio con cancha de exhibición, gradas y marcador.",
					"Pantalla de inicio moderna: título libre, un gran botón JUGAR que respira y la cantidad de jugadores en línea.",
					"Iconos propios para monedas, tienda, balón y flechas, en lugar de emojis.",
					"Botón de tienda compacto con su tecla a la vista.",
				},
			},
			{
				name = "Mejoras",
				items = {
					"La plaza usa la mitad de piezas, así que va más ligera.",
					"La sala de espera respira mejor en celular.",
				},
			},
			{
				name = "Arreglos",
				items = {
					"El engranaje ya no tapa el reloj en celulares angostos.",
					"El mensaje de lista de salas vacía queda centrado.",
					"En la tienda, el nombre de un producto ya no se mete debajo de su precio.",
					"Las gradas y los pisos de la plaza ya se ven planos.",
				},
			},
		},
	},
	{
		version = "0.13.0",
		date = "5 dic 2026",
		title = "Salas privadas y salas fijas",
		summary = "Juega solo con tus amigos o entra a las salas de siempre.",
		sections = {
			{
				name = "Salas",
				items = {
					"Salas privadas: se crean con código, solo para amigos o con contraseña. Solo entra quien es admitido y los intentos son limitados.",
					"Página para crear una sala privada, unirte por código y volver al Hub.",
					"Las salas privadas en espera aparecen en la lista con su candado.",
					"Sala 1 y Sala 2 existen siempre. La 3 y la 4 aparecen cuando hace falta gente.",
					"Si caes en otro servidor, el juego te ofrece volver a tu asiento guardado.",
				},
			},
		},
	},
	{
		version = "0.12.0",
		date = "4-5 dic 2026",
		title = "Tienda con precios y Robux",
		summary = "La tienda ya tiene precios definitivos y se puede pagar también con Robux.",
		sections = {
			{
				name = "Tienda",
				items = {
					"Precios definitivos para los cosméticos, de 400 a 9.999 monedas.",
					"Cada cosmético también se puede comprar con Robux, y la tienda recuerda tus compras anteriores.",
					"Tu saldo no se pierde por caídas de conexión ni por gastos rechazados.",
					"Si se retira un cosmético, te devolvemos lo que pagaste.",
				},
			},
			{
				name = "Decisión",
				items = {
					"El juego no tendrá poderes. Se quita la pestaña PODERES de la tienda.",
				},
			},
		},
	},
	{
		version = "0.11.0",
		date = "4 dic 2026",
		title = "Ver partidos y volver a tu asiento",
		summary = "Mira partidos completos y no pierdas tu lugar si se corta la conexión.",
		sections = {
			{
				name = "Salas",
				items = {
					"Puedes ver un partido completo desde la vista previa, con su propia barra para salir.",
					"Si te desconectas, tu asiento se guarda 60 segundos. El partido sigue y los bots te cubren.",
					"Al volver, el Hub te ofrece VOLVER A TU PARTIDO. Regresas a tu lado, o al otro si prefieres.",
					"Si te vas a propósito, tu asiento se libera.",
					"La sala de espera avisa que los colores se votan, y el botón UNIRME tiene más espacio en celular.",
				},
			},
		},
	},
	{
		version = "0.10.0",
		date = "3-4 dic 2026",
		title = "Buscador de salas y sala de espera",
		summary = "Elige dónde jugar, mira partidos en vivo y espera con tu equipo.",
		sections = {
			{
				name = "Salas",
				items = {
					"Buscador de salas con el estilo del menú: cada fila muestra quién juega y tiene un ojo para mirar partidos en curso.",
					"Sala de espera con 8 asientos (4 por lado), marca de anfitrión, cambio de lado e inicio. Los equipos se equilibran solos.",
					"JUGAR abre el buscador de salas.",
					"Vista en vivo de un partido, con minicancha, marcador y reloj.",
					"Cada sala usa sus propios colores.",
					"Los nombres de las salas salen del nombre de usuario.",
				},
			},
			{
				name = "Mejoras",
				items = {
					"Botones más grandes en celular.",
					"Los jugadores de una sala terminada pueden crear o unirse a otra al instante.",
					"Abrir el buscador ya no se come un toque rápido.",
				},
			},
			{
				name = "Bots",
				items = {
					"Un bot que apoya a un humano se abre por un costado y no le estorba la jugada.",
				},
			},
		},
	},
	{
		version = "0.9.0",
		date = "3 dic 2026",
		title = "Varios partidos a la vez",
		summary = "El servidor ya aguanta varios partidos al mismo tiempo, y puedes mirarlos.",
		sections = {
			{
				name = "Salas",
				items = {
					"Varios partidos al mismo tiempo, cada uno independiente.",
					"Salas públicas: se pueden ver en una lista en vivo, entrar, salir y empezar.",
					"Espectadores: mira un partido sin ocupar puesto ni controlar nada.",
					"Cada sala guarda su propia lista de jugadores y sus colores.",
				},
			},
		},
	},
	{
		version = "0.8.0",
		date = "2 dic 2026",
		title = "Nace el Hub",
		summary = "Un espacio para caminar entre partidos y servidores más grandes.",
		sections = {
			{
				name = "Novedades",
				items = {
					"Hub 3D animado: caminas con tu avatar entre partidos. Tu avatar se esconde mientras juegas.",
					"Los servidores admiten hasta 28 jugadores.",
					"Al terminar un partido, su cupo se libera para otro.",
				},
			},
			{
				name = "Visual",
				items = {
					"Repaso de la cancha y del marcador, sin cambiar cómo se juega.",
				},
			},
		},
	},
	{
		version = "0.7.0",
		date = "1-2 dic 2026",
		title = "Monedas y tienda",
		summary = "Ganas monedas jugando y las gastas en personalizar tu disco.",
		sections = {
			{
				name = "Tienda",
				items = {
					"Cada partido da monedas, y tu saldo aparece en el lobby.",
					"Tienda de cosméticos para tu disco, con la tecla Z. El servidor valida cada compra.",
					"14 cosméticos nuevos en estilo cartoon plano, más pequeños y apagados para que luzcan sobre el disco.",
					"Se retiran los lentes de sol y el bigote, y quien los compró recuperó su dinero.",
				},
			},
			{
				name = "Lobby",
				items = {
					"Placas de equipo: te paras en tu lado del lobby.",
					"Al terminar un partido vuelves al lobby.",
					"Mensajes claros al unirte a un equipo.",
				},
			},
			{
				name = "Bots",
				items = {
					"El 4 contra 4 con bots es más coordinado y ya no se persiguen en círculos.",
				},
			},
		},
	},
	{
		version = "0.6.0",
		date = "1 dic 2026",
		title = "Llegan los bots",
		summary = "Si falta gente, el partido se llena solo.",
		sections = {
			{
				name = "Bots",
				items = {
					"Los equipos incompletos se llenan con bots equilibrados, marcados con una etiqueta BOT.",
					"Cuando entra un humano, reemplaza a un bot y empieza con sus estadísticas limpias.",
					"Presionan de a uno, sin amontonarse, y si hay un humano cerca, él tiene prioridad.",
					"Apoyan a su compañero abriéndose a un lado, sin estorbarle.",
					"Pasan por carriles despejados, reciben pases de verdad e interceptan balones sueltos.",
					"Juegan como una persona promedio: sus tiros no son perfectos y ceden la pelota disputada a un humano cercano.",
				},
			},
			{
				name = "Lobby",
				items = {
					"Entre partidos, el descanso se hace en una sala compartida.",
				},
			},
			{
				name = "Mejoras",
				items = {
					"Nueva conexión más eficiente, con mejor predicción de movimiento.",
					"Los textos largos de los premios en español ya caben en el aviso.",
				},
			},
		},
	},
	{
		version = "0.5.0",
		date = "30 nov 2026",
		title = "Lobby, descanso y MVP",
		summary = "Ahora hay un lobby donde esperar, puntos por jugar bien y un MVP en cada partido.",
		sections = {
			{
				name = "Lobby",
				items = {
					"Lobby jugable con una cancha de práctica.",
					"Descanso de 20 segundos entre partidos.",
					"Silbato final al terminar el partido.",
				},
			},
			{
				name = "Puntos y MVP",
				items = {
					"Sumas o restas puntos según lo bien o mal que juegas: pases, asistencias, entradas, tiros y pérdidas.",
					"Las asistencias cuentan aunque el pase se desvíe en un rival.",
					"Las entradas solo cuentan si ganas la pelota.",
					"Pasarse el balón sin avanzar ya no da puntos.",
					"Perder el balón en una jugada peligrosa resta puntos. En medio campo, no.",
					"Los puntos que se pierden salen en rojo.",
					"Al final se elige al MVP. Si hay empate, cuentan las jugadas defensivas.",
					"La tabla de MVP se ve en el lobby durante el descanso.",
				},
			},
			{
				name = "Avisos",
				items = {
					"Los premios salen como notificaciones pequeñas y apiladas, estilo Roblox, en la esquina derecha.",
					"Respetan la zona segura del celular.",
				},
			},
			{
				name = "Visual",
				items = {
					"Colores de equipo más legibles y estables.",
				},
			},
		},
	},
	{
		version = "0.4.0",
		date = "29 nov 2026",
		title = "Reglas del partido, celular y ajustes",
		summary = "El partido tiene reloj y reglas, y se puede jugar desde el celular.",
		sections = {
			{
				name = "Partido",
				items = {
					"Reloj de partido: 4 minutos de juego real.",
					"Gol de oro: si hay empate al final, quien marque primero en la prórroga gana.",
					"Goleada: con 5 goles de ventaja, el partido termina en el acto.",
					"Los goles se tiñen con el color del equipo que anota.",
					"Ayuda contra escapadas: cuando un atacante se escapa solo, los últimos defensores reciben una ayuda para recuperar.",
				},
			},
			{
				name = "Controles",
				items = {
					"Celular: joystick flotante de 8 direcciones y botón de patear.",
				},
			},
			{
				name = "Ajustes",
				items = {
					"Ventana de ajustes animada, con volumen por tipo de sonido y un espacio para canjear códigos.",
					"Votación de color de equipo: el resultado se aplica en todo el menú y el partido.",
				},
			},
			{
				name = "Sonido",
				items = {
					"Un séptimo ambiente de estadio en la rotación.",
					"Sonido en cada toque de balón, también al conducirlo.",
				},
			},
			{
				name = "Visual",
				items = {
					"Portada original del juego y arte cuadrado con sus colores.",
				},
			},
		},
	},
	{
		version = "0.3.0",
		date = "27-28 nov 2026",
		title = "Menú vivo y sonido de estadio",
		summary = "El menú principal ya tiene vida y el estadio suena.",
		sections = {
			{
				name = "Novedades",
				items = {
					"Elegir equipo: al entrar escoges rojo o azul.",
					"Menú principal con vida: unos bots juegan tiki-taka con física real en la pantalla de inicio.",
				},
			},
			{
				name = "Sonido",
				items = {
					"El estadio reacciona a lo que pasa en la cancha: ambiente, público y jugadas.",
				},
			},
			{
				name = "Arreglos",
				items = {
					"Los saques que se quedaban trabados ahora se liberan solos.",
				},
			},
		},
	},
	{
		version = "0.2.0",
		date = "27 nov 2026",
		title = "Llega el 4 contra 4",
		summary = "El juego pasa a ser un partido de 4 contra 4 con su propio estilo.",
		sections = {
			{
				name = "Novedades",
				items = {
					"Partidos de 4 contra 4, con equipos que se reparten solos de forma equilibrada.",
					"El juego adopta su nombre: Simple Soccer Game.",
				},
			},
			{
				name = "Visual",
				items = {
					"Nuevo estadio en 2D, con el círculo central bien marcado.",
					"Cada disco muestra la cara del jugador y su número de camiseta.",
					"Marcador nuevo y pantalla de carga con un esquema táctico.",
					"Animación de gol rehecha, mucho más fluida.",
				},
			},
			{
				name = "Mejoras",
				items = {
					"El movimiento se ve continuo, a 60 cuadros por segundo.",
					"Tu disco y la pelota responden más rápido.",
				},
			},
		},
	},
	{
		version = "0.1.0",
		date = "25 nov 2026",
		title = "Los cimientos",
		summary = "Nace el juego: física de discos y partidos en línea.",
		sections = {
			{
				name = "Novedades",
				items = {
					"Física de discos hecha a medida: movimiento, choques y rebotes del balón.",
					"Partido completo: saque inicial, goles y reinicios.",
					"Juego en línea: tu disco responde al instante y los demás se ven suaves aunque tengan ping.",
					"Probado con diez jugadores a la vez.",
				},
			},
		},
	},
}

return ChangelogData
