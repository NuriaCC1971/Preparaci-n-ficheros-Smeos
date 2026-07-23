# Automatizacion SmeosPreparation

Esta automatizacion prepara los ficheros de instalacion SMEOS para PRE-PRO a partir del flujo descrito en `SmeosPreparation.feature`.

## Uso

## Pantalla interactiva

Para abrir la pantalla, haz doble clic en:

```text
C:\PROYECTO\Automatizaciones\Abrir_SmeosPreparation.vbs
```

En la pantalla solo tienes que indicar la version, por ejemplo:

```text
21.85.000
```

Y pulsar `Ejecutar`.

La pantalla no pide rutas. Usa siempre los valores por defecto de la automatizacion:

- `Publicaciones`: `\\ESTPRFSPD01\fsDEV\PUBLICACIONES\Apli_CLASS`
- `LocalFolder`: `%TEMP%\SMEOS_PREP`
- `ColumbusUpdate`: se calcula como `\\ESTPRFSPD01\fsDEV\PUBLICACIONES\Apli_CLASS\ColumbusUpdates`

## PowerShell

Ejemplo:

```powershell
.\Automatizaciones\SmeosPreparation.ps1 `
  -ApliclassNumber "21.85.000"
```

Con ese comando se usan estas rutas por defecto:

- `Publicaciones`: `\\ESTPRFSPD01\fsDEV\PUBLICACIONES\Apli_CLASS`
- `ColumbusUpdate`: `\\ESTPRFSPD01\fsDEV\PUBLICACIONES\Apli_CLASS\ColumbusUpdates`
- `LocalFolder`: `%TEMP%\SMEOS_PREP`

Si no se indica `ApliclassNumber` ni `ApliclassVersion`, el script pedira la version numerica en pantalla:

```powershell
.\Automatizaciones\SmeosPreparation.ps1
```

Para parche:

```powershell
.\Automatizaciones\SmeosPreparation.ps1 `
  -ApliclassNumber "21.85.001"
```

Si necesitas usar otras rutas, puedes indicarlas manualmente:

```powershell
.\Automatizaciones\SmeosPreparation.ps1 `
  -ApliclassNumber "21.85.001" `
  -Publicaciones "\\SERVIDOR\RECURSO\PUBLICACIONES\Apli_CLASS" `
  -ColumbusUpdate "\\SERVIDOR\RECURSO\PUBLICACIONES\Apli_CLASS\ColumbusUpdates" `
  -LocalFolder "%TEMP%\SMEOS_PREP"
```

## Parametros

- `Tipo`: `Release` o `Patch`. Es opcional. Si no se indica, se calcula desde la version: si acaba en `.000` es `Release`; si acaba en `.001`, `.002`, etc. es `Patch`.
- `ApliclassNumber`: parte numerica de la carpeta APLICLASS, con formato `NN.NN.NNN`. Por ejemplo, `21.85.000` se transforma en `Apli_CLASS_2185000`.
- `ApliclassVersion`: nombre exacto de la carpeta de version que existe en publicaciones. Es opcional y sirve para casos excepcionales.
- `Year`: carpeta de anio dentro de ColumbusUpdate. Si se informa `ApliclassNumber`, se calcula automaticamente: `20` equivale a `2025`, `21` equivale a `2026`, `22` equivale a `2027`, etc.
- `Version`: carpeta de version dentro del anio. Si se informa `ApliclassNumber`, se usa automaticamente ese mismo valor. Por ejemplo, `21.85.000` crea `ColumbusUpdates\2026\21.85.000`.
- `Publicaciones`: ruta base donde esta publicada la version actual. Por defecto: `\\ESTPRFSPD01\fsDEV\PUBLICACIONES\Apli_CLASS`.
- `ColumbusUpdate`: ruta base de ColumbusUpdates. Por defecto: `\\ESTPRFSPD01\fsDEV\PUBLICACIONES\Apli_CLASS\ColumbusUpdates`. Tambien se acepta `Columbus` como alias.
- `LocalFolder`: ruta local donde se recrea la carpeta `SMEOS`. Por defecto: `%TEMP%\SMEOS_PREP`.

## Salidas

- Recrea `SMEOS` en la carpeta local indicada.
- Copia la version actual desde publicaciones a `ColumbusUpdates\Year\Version`.
- Crea las carpetas de coleccion segun el tipo:
  - `Release`: `Sage200cSTD`, `Sage200c`, `SDC`, `SDcSTD`
  - `Patch`: `Sage200c`, `SDC`
- Copia la version a local y elimina `Requirements\SQLEXPR_x86_ESN.exe`.
- Genera `SmeosVersionData.properties` con la ruta actual y la version anterior detectada.
- Genera los ZIPs de `Sage200c` y `SDC` desde la carpeta APLICLASS preparada para cada coleccion, no desde la carpeta raiz `SMEOS`, y los copia a sus carpetas de ColumbusUpdate.
- Copia `PowerShellUpdate_SubsUnits.ps1` desde la version anterior.
- Si la version es `Release`, prepara `GenericUpdate` para `Sage200c`, `Sage200cSTD`, `SDC` y `SDcSTD`.
- Si la version es `Patch`, no genera `GenericUpdate`.

## Nota

La version anterior se detecta como la carpeta mas reciente dentro de `ColumbusUpdates\Year`, excluyendo la version que se esta preparando.

Para `GenericUpdate`, la version origen es la release anterior, excluyendo patches. Por ejemplo, para `21.85.000` se buscara una version anterior terminada en `.000`, como `21.84.000`.

El origen esperado de cada `GenericUpdate` puede ser una carpeta:

```text
\\ESTPRFSPD01\fsDEV\PUBLICACIONES\Apli_CLASS\ColumbusUpdates\YEAR\VERSION_ANTERIOR\<Collection>\GenericUpdate
```

o un ZIP con nomenclatura `GenericUpdate` + version + producto:

```text
\\ESTPRFSPD01\fsDEV\PUBLICACIONES\Apli_CLASS\ColumbusUpdates\YEAR\VERSION_ANTERIOR\<Collection>\GenericUpdate*VERSION_ANTERIOR*<Collection>*.zip
```

La automatizacion acepta la version con puntos o sin puntos. Por ejemplo, para `21.82.000` y `Sage200c`, buscara un ZIP que empiece por `GenericUpdate`, contenga `21.82.000` o `2182000`, y contenga `Sage200c`. Si existe el ZIP, lo descomprime en local antes de modificar y validar los ficheros.

Para las colecciones estandar, el ZIP origen puede mantener el nombre del producto base:

- `Sage200cSTD` puede usar `GenericUpdate_2182000_Sage200c.zip`.
- `SDcSTD` puede usar `GenericUpdate_2182000_SDC.zip`.

El ZIP generado mantiene ese nombre de producto y solo cambia la nomenclatura de version.

Despues de descomprimir, comprueba que todos los ficheros del origen se hayan copiado a la carpeta local antes de comprimir de nuevo. Tambien limpia atributos de solo lectura para poder modificar los ficheros necesarios.

El ZIP generado mantiene el nombre del ZIP origen, cambiando la nomenclatura de la version anterior por la version actual. Por ejemplo:

```text
GenericUpdate_21.82.000_Sage200c.zip -> GenericUpdate_21.85.000_Sage200c.zip
GenericUpdate_2182000_Sage200c.zip   -> GenericUpdate_2185000_Sage200c.zip
```

El ZIP generado se copia a:

```text
\\ESTPRFSPD01\fsDEV\PUBLICACIONES\Apli_CLASS\ColumbusUpdates\YEAR\VERSION_ACTUAL\<Collection>\GenericUpdate*VERSION_ACTUAL*<Collection>*.zip
```

Al finalizar, se borra la carpeta temporal local:

```text
%TEMP%\SMEOS_PREP\SMEOS
```

Despues, si la carpeta superior queda vacia, tambien se borra:

```text
%TEMP%\SMEOS_PREP
```

## Simulacion en Python

Para revisar que rutas y acciones usaria la automatizacion sin modificar ficheros:

```powershell
python C:\PROYECTO\Automatizaciones\Simular_SmeosPreparation.py 21.85.000
```

Esta simulacion no crea, no borra, no copia y no comprime ficheros.
