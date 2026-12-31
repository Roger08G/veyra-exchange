# Operación persistente en Anvil

El entorno privado simula un mercado en la máquina del operador. Requiere Forge, Cast y Anvil v1.8.3, Python 3.10 o superior y las dependencias del [despliegue](./deploy.md). Los ejemplos se ejecutan desde la raíz de Veyra con un directorio de datos hermano al repositorio. Funcionan con PowerShell y Bash.

Esta guía gestiona el mercado de referencia. Los [mercados con contratos externos](./mercados.md) usan su propio manifiesto y el mismo monitor y sincronizador.

## Crear y reanudar

La primera orden crea un directorio nuevo, despliega la instancia una sola vez y guarda el primer bloque recuperable. La segunda arranca el servicio en primer plano.

```sh
python script/ops/instance.py init --home ../veyra-050
python script/ops/instance.py start --home ../veyra-050 --port 8545
```

El supervisor enlaza Anvil con `127.0.0.1`, deshabilita CORS y usa trece cuentas locales de prueba. Los cinco firmantes con permisos son emisor, administrador, oráculo, guardián y tesorería. Las otras ocho direcciones son participantes. Las cuentas desbloqueadas de Anvil permiten que un proceso con acceso al RPC actúe como cualquiera de ellas. Opera con una sola cuenta de sistema de confianza y mantén el puerto en loopback, sin túneles ni reenvíos.

`instance.json` contiene el identificador de instancia, las direcciones de roles y contratos, las huellas SHA-256 del código, los hashes de las transacciones de despliegue y su primer bloque. `start` valida ese bloque, los recibos, las cuentas y el código después de cargar el checkpoint. Conserva las direcciones, los nonces y el historial. Un segundo supervisor sobre el mismo directorio se rechaza. Volver a ejecutar `init` sobre un directorio existente también falla.

Para v0.5.0 crea un directorio nuevo, incluso si vienes de v0.1.0, v0.2.0, v0.3.0 o v0.4.0. No hay migración automática de saldos ni de préstamos. Un checkpoint restaura el bytecode y el estado del despliegue original. Conserva su copia y la revisión de código correspondiente si necesitas consultar ese historial.

## Vigilar el riesgo

Cada manifiesto incluye la dirección y huella de `RiskEngine`. El monitor identifica salud inferior a 11 000 puntos básicos y simula tres caídas de precio. Para consultar el préstamo 1 usa `python script/ops/liquidation.py --home ../veyra-050 --port 8545 --loan-id 1`. La consulta requiere una posición activa y precio vigente. [Límites y ejecución local](./riesgo.md)

## Mantener la valoración disponible

En mercados con más de ocho posiciones, deja el [sincronizador de cartera](../script/ops/sync_portfolio.py) en otra terminal. El monitor solo lee. El sincronizador sí envía transacciones con la cuenta local de prueba `payer`. Verifica primero la identidad del despliegue. Cualquier cuenta puede ejecutar `syncPortfolio` sin disponer de permisos administrativos.

```sh
python script/ops/sync_portfolio.py --home ../veyra-050 --port 8545 --watch 10
```

Sin `--watch` completa una pasada y termina. El proceso comprueba el tiempo pendiente de Anvil y prepara el minuto actual y el siguiente. Con hasta ocho préstamos la valoración directa está disponible y el proceso omite la preparación. El resultado identifica cada ventana por inicio, posiciones procesadas, total y estado completo. Se registran hash y gas de cada transacción. Al quedar preparadas ambas no se envían transacciones de mantenimiento adicionales hasta que sea necesario.

Cada minuto se procesa un máximo de 1 000 posiciones por ventana en 16 lotes de hasta 64. En el ensayo a capacidad completa una ventana supera el límite de gas de un solo bloque. El trabajo se reparte entre varios bloques. Cambiar el precio invalida ambas ventanas. Repetir el mismo precio renueva su vigencia sin borrar el progreso. El sincronizador nunca publica precios.

Si faltan lotes, las consultas de patrimonio y las operaciones que lo usan esperan a que se complete la ventana actual. Las devoluciones y las liquidaciones elegibles pueden continuar. Si el reloj de una instancia parada avanza varios minutos, ejecuta una pasada antes de operar. Si el proceso agota el número de intentos por cambios continuos del mercado, revisa el monitor y la frecuencia de publicaciones y vuelve a lanzarlo.

## Detener y reanudar

Para parar, interrumpe el sincronizador con Ctrl+C, suspende los envíos de los actores y ejecuta desde otra terminal:

```sh
python script/ops/instance.py stop --home ../veyra-050
```

El supervisor comprueba el pool de transacciones, guarda el último bloque confirmado y responde con su hash antes de cerrar. Vuelve a usar `start` para retomar ese mismo mercado. En `running.json` se identifica la sesión activa y en `stopped.json` el último cierre confirmado.

## Copiar y restaurar

Con la instancia en ejecución o detenida, exporta una copia a un nombre de archivo nuevo. El comando imprime el número de bloque, su hash y la huella SHA-256 del archivo completo. Conserva la huella por separado y guarda el archivo en un almacenamiento distinto al del directorio de operación para cubrir una pérdida de disco.

```sh
python script/ops/instance.py backup --home ../veyra-050 --output ../veyra-copia-01.zip
python script/ops/instance.py restore --home ../veyra-restaurada --from ../veyra-copia-01.zip --sha256 HUELLA_DE_LA_COPIA
python script/ops/instance.py start --home ../veyra-restaurada --port 8546
```

Una copia en vivo incluye un único bloque estable. Si llegan operaciones durante la captura, se repite hasta cinco veces. Si el bloque sigue avanzando, pausa los envíos y repite la orden. La copia offline usa el checkpoint durable. El ZIP contiene el descriptor y el estado nativo de Anvil con saldos, código, almacenamiento, bloques, recibos y estados históricos. El operador puede comprobar el archivo por separado con `Get-FileHash -Algorithm SHA256` en PowerShell o `sha256sum` en Linux.

La restauración verifica la huella suministrada y las del contenido, carga la cadena en un proceso temporal aislado y verifica el hash del bloque restaurado, el despliegue y los contratos. Instala la copia en un directorio nuevo después de esas comprobaciones. Usa un puerto distinto para ensayarla mientras sigue operando la instancia original. Al finalizar, detén la copia con `stop --home ../veyra-restaurada`.

## Interrupciones y alcance de la persistencia

El supervisor comprueba el bloque cada dos segundos y, si ha cambiado, reemplaza `checkpoint.zip` tras escribir y sincronizar un archivo temporal completo. El tiempo de compresión y escritura aumenta con el historial. Si el proceso o la máquina caen de forma abrupta, el punto recuperable es el último checkpoint completo. Una transacción recibida después puede requerir conciliación por hash antes de que su actor la vuelva a enviar. Una copia de seguridad exportada permite elegir un bloque anterior conocido.

Si un fallo del supervisor deja Anvil aún disponible, el siguiente `start` detecta ese servicio al verificar el puerto registrado. Pausa los envíos, realiza una copia en vivo con `backup` y pruébala con `restore` en otro directorio antes de cerrar el proceso anterior. Si se pierde el archivo o falla la integridad de `checkpoint.zip`, utiliza una copia exportada cuya huella conozcas. Guarda el directorio afectado para comparar qué operaciones llegaron a confirmarse.

## Ensayo con deuda viva

```sh
python script/ops/recovery_drill.py
```

El [ensayo de recuperación](../script/ops/recovery_drill.py) crea un mercado temporal independiente. Un proveedor aporta 1 000 MockUSD y un prestatario abre por 500 MockUSD con 1 MockETH de garantía. Se adelanta un año el reloj para que la copia contenga 40 MockUSD de interés exigible. El ensayo compara también el principal agregado, el peso anual y el progreso de ambas ventanas en origen y copia. Verifica el rechazo del segundo despliegue y del segundo supervisor, exporta la copia, detiene el origen y comprueba su reanudación. También verifica que una escritura interrumpida conserva íntegro el checkpoint anterior. Una huella incorrecta o un fichero de estado dañado impiden instalar la copia.

Después se restaura el mismo bloque en otro puerto y se comparan los saldos, la deuda, el colateral, el patrimonio, las participaciones, el recibo de apertura, el saldo nativo y el nonce del prestatario. El monitor observa la siguiente secuencia en la copia:

| Bloque | Operación | Resultado del monitor |
| --- | --- | --- |
| Restaurado | El precio está caducado. | `warning`, motivo `price_unavailable` y `liquidatableIds: null`. |
| Un segundo después | El oráculo publica 630 MockUSD por MockETH. | `warning`, motivo `liquidatable_positions` e ID del préstamo elegible. |
| Dos segundos después | El prestatario cierra mediante `repayAll`. | `ok`, deuda cero y lista vacía de posiciones liquidables. |

La caja de la copia queda en 1 040,000002 MockUSD. Queda 1 MockUSD de reserva segregada y se libera 1 MockETH. La instancia de origen conserva la posición activa por 540 MockUSD y el mismo hash de bloque. El informe en `cache/operations/recovery-drill.json` guarda los estados, las tres observaciones del monitor, el hash de la copia y los identificadores de transacción que verifican el ensayo.
