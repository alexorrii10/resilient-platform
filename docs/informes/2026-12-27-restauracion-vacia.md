# Incidente: la restauración terminó «sana» y la base de datos estaba vacía

- **Fecha y duración:** 2026-12-27, prueba 7. Unos 15 minutos hasta saber qué pasaba.
- **Impacto:** el 100 % de las peticiones falló desde el borrado. Las copias estaban intactas, así que no se perdió nada, pero la restauración no llegó a ocurrir.
- **Cómo se detectó:** la prueba esperaba a que la API pudiera leer, y eso no pasaba. **Kubernetes y Argo CD lo daban todo por sano.**

## Cronología (hora UTC)

| Hora | Qué pasó |
|---|---|
| 23:28:13 | Se borra el clúster de PostgreSQL con sus volúmenes. Llega a Git el commit que pide restaurarlo |
| 23:28:26 | Argo CD ve un commit nuevo y sincroniza `database` **con la carpeta antigua**: PostgreSQL ejecuta `initdb` y nace vacío |
| 23:29:59 | La aplicación raíz cambia la carpeta a `recovery-local`. El clúster ya existe, así que solo cambia el texto de su configuración |
| 23:30:34 | Las tres instancias están listas. Todo aparece sano |
| 23:37 | Se ve el primer problema: la API recibe `password authentication failed` |
| 23:38 | Se reinician los Pods de la API. Ahora conectan y devuelven 500: no hay tablas |

## Causa

Dos fallos independientes, y el primero tapaba al segundo:

1. **Las credenciales murieron con la base de datos.** El operador guardaba la contraseña en un Secret propio del clúster. Al recrearlo generó otra, y la API seguía con la vieja.
2. **`selfHeal: false` no impide recrear la base de datos.** Solo evita corregir cambios manuales. Un commit nuevo, aunque sea de otra cosa, dispara la sincronización y crea lo que falte.

No se detectó antes porque la decisión 0004 se escribió leyendo la documentación, sin probarla.

## Qué funcionó y qué no

- **Funcionó:** las copias. Había una copia base y todo el WAL, y el nombre distinto del archivo nuevo evitó escribir encima de la copia buena.
- **No funcionó:** las comprobaciones de salud. Una base de datos vacía es, para Kubernetes, una base de datos perfecta.

## Acciones

| Acción | Evita que ocurra / lo detecta antes / reduce el impacto | Hecha |
|---|---|---|
| `database` deja de sincronizarse sola y solo se crea la primera vez ([0004](../decisiones/0004-la-base-de-datos-no-se-autocorrige.md)) | Evita que ocurra | Sí |
| La API usa un rol y un Secret propios, que sobreviven a la base de datos | Evita que ocurra | Sí |
| La restauración comprueba que el clúster nació de una copia, que las tablas existen y que los datos coinciden | Lo detecta antes | Sí |
| Se hace una copia base nada más restaurar: el archivo nuevo empieza sin ninguna | Reduce el impacto del siguiente desastre | Sí |
| Alerta si la tabla de reservas queda vacía | Lo detecta antes | No |

## La prueba repetida

Con los arreglos se hicieron tres repeticiones seguidas. Cada una restauró desde el archivo que había dejado la anterior.

| | Rep. 1 | Rep. 2 | Rep. 3 |
|---|---|---|---|
| Lecturas recuperadas | 78 s | 79 s | 77 s |
| Escrituras recuperadas | 87 s | 87 s | 85 s |
| Mismos datos que antes | Sí, 368 filas | Sí, 388 filas | Sí, 408 filas |

Es una base de datos de unos cientos de filas. **El tiempo crece con el tamaño**, así que estos segundos no sirven para prometer nada con datos reales.

**Lo que se pierde en un desastre real.** Las tres repeticiones archivaban el último cambio justo antes de borrar. Se hizo una cuarta sin esa ayuda: de 428 reservas volvieron 408. **Se perdieron las 20 escritas segundos antes.** PostgreSQL archiva cada 5 minutos como máximo (`archive_timeout`), y esa es la pérdida que hay que prometer si desaparecen a la vez las tres instancias y sus discos. Reducirla exige una réplica en otro sitio o un `archive_timeout` más corto, que ocupa más espacio.

Hubo tres intentos previos que no cuentan, y cada uno enseñó algo:

1. **La API no podía conectarse** tras integrar los permisos mínimos. CloudNativePG quita a todos el permiso `CONNECT` y el PostgreSQL de las pruebas no. Las pruebas imitan ahora al clúster.
2. **La comprobación de escritura tenía mal las comillas.** Los datos habían vuelto, pero no se midió la escritura.
3. **La primera escritura recibió `409`.** Se había guardado, pero la API no la confirmó porque aún no había réplica, y la prueba la repitió sin `Idempotency-Key`. La plataforma actuó bien y el cliente mal.

El tercer intento terminó antes de hacer la copia base nueva. Desde entonces el guion se niega a borrar una base de datos sin copia terminada.
