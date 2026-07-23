import argparse
import os
import re
from pathlib import Path


PUBLICACIONES_DEFAULT = Path(r"\\ESTPRFSPD01\fsDEV\PUBLICACIONES\Apli_CLASS")
LOCAL_FOLDER_DEFAULT = Path(os.environ.get("TEMP", r"C:\Temp")) / "SMEOS_PREP"


COLLECTIONS_BY_TYPE = {
    "Release": ["Sage200cSTD", "Sage200c", "SDC", "SDcSTD"],
    "Patch": ["Sage200c", "SDC"],
}

ZIP_COLLECTIONS = ["Sage200c", "SDC"]
GENERIC_UPDATE_COLLECTIONS = ["Sage200c", "Sage200cSTD", "SDC", "SDcSTD"]


def parse_version(version: str) -> tuple[str, str, str]:
    match = re.fullmatch(r"(\d{2})\.(\d{2})\.(\d{3})", version)
    if not match:
        raise ValueError("La version debe tener el formato NN.NN.NNN. Ejemplo: 21.85.000")
    return match.group(1), match.group(2), match.group(3)


def get_year(version: str) -> str:
    short_year, _, _ = parse_version(version)
    return str(2005 + int(short_year))


def get_tipo(version: str) -> str:
    _, _, patch_number = parse_version(version)
    return "Release" if patch_number == "000" else "Patch"


def get_apliclass_folder(version: str) -> str:
    return f"Apli_CLASS_{version.replace('.', '')}"


def find_previous_version(year_path: Path, current_version: str) -> Path | None:
    if not year_path.is_dir():
        return None

    candidates = [
        item for item in year_path.iterdir()
        if item.is_dir() and item.name != current_version
    ]
    if not candidates:
        return None

    return sorted(candidates, key=lambda item: item.stat().st_mtime, reverse=True)[0]


def find_previous_release(year_path: Path, current_version: str) -> Path | None:
    if not year_path.is_dir():
        return None

    candidates = [
        item for item in year_path.iterdir()
        if item.is_dir()
        and item.name != current_version
        and re.fullmatch(r"\d{2,4}\.\d{2}\.000", item.name)
    ]
    if not candidates:
        return None

    return sorted(candidates, key=lambda item: item.name, reverse=True)[0]


def status(path: Path) -> str:
    return "existe" if path.exists() else "no existe"


def print_step(title: str) -> None:
    print()
    print(title)
    print("-" * len(title))


def simulate(version: str, publicaciones: Path, local_folder: Path) -> None:
    year = get_year(version)
    tipo = get_tipo(version)
    apliclass_folder = get_apliclass_folder(version)
    columbus_update = publicaciones / "ColumbusUpdates"

    public_version_path = publicaciones / apliclass_folder
    columbus_year_path = columbus_update / year
    columbus_version_path = columbus_year_path / version
    columbus_apliclass_path = columbus_version_path / apliclass_folder
    smeos_local_path = local_folder / "SMEOS"
    local_apliclass_path = smeos_local_path / apliclass_folder

    previous_version = find_previous_version(columbus_year_path, version)
    previous_release = find_previous_release(columbus_year_path, version)

    print("SIMULACION SMEOS")
    print("================")
    print(f"Version informada: {version}")
    print(f"Carpeta APLICLASS: {apliclass_folder}")
    print(f"Anio ColumbusUpdate: {year}")
    print(f"Tipo detectado: {tipo}")
    print(f"Publicaciones: {publicaciones}")
    print(f"ColumbusUpdate: {columbus_update}")
    print(f"LocalFolder: {local_folder}")

    print_step("Comprobaciones")
    print(f"{public_version_path} -> {status(public_version_path)}")
    print(f"{columbus_update} -> {status(columbus_update)}")
    print(f"{columbus_year_path} -> {status(columbus_year_path)}")
    if previous_version:
        print(f"Version anterior detectada: {previous_version}")
    else:
        print("Version anterior detectada: no encontrada")
    if tipo == "Release":
        if previous_release:
            print(f"Release anterior para GenericUpdate: {previous_release}")
        else:
            print("Release anterior para GenericUpdate: no encontrada")

    print_step("Acciones que realizaria")
    print(f"1. Recrear carpeta temporal local: {smeos_local_path}")
    print(f"2. Crear destino: {columbus_version_path}")
    print(f"3. Copiar {public_version_path} -> {columbus_apliclass_path}")
    print(f"4. Crear carpetas de coleccion: {', '.join(COLLECTIONS_BY_TYPE[tipo])}")
    print(f"5. Copiar version a local: {columbus_apliclass_path} -> {local_apliclass_path}")
    print(f"6. Eliminar SQL si existe: {local_apliclass_path / 'Requirements' / 'SQLEXPR_x86_ESN.exe'}")
    print("7. Generar SmeosVersionData.properties")
    print(f"8. Generar ZIPs de instalacion para: {', '.join(ZIP_COLLECTIONS)}")
    print("9. Copiar PowerShellUpdate_SubsUnits.ps1 desde la version anterior")
    if tipo == "Release":
        print(f"10. Generar GenericUpdate para: {', '.join(GENERIC_UPDATE_COLLECTIONS)}")
    else:
        print("10. Omitir GenericUpdate porque la version es Patch")
    print(f"11. Limpiar temporales locales: {smeos_local_path}")

    print()
    print("Nota: esta simulacion no crea, no borra, no copia y no comprime ficheros.")


def main() -> None:
    parser = argparse.ArgumentParser(description="Simula la preparacion SMEOS sin modificar ficheros.")
    parser.add_argument("version", help="Version numerica. Ejemplo: 21.85.000")
    parser.add_argument("--publicaciones", default=str(PUBLICACIONES_DEFAULT), help="Ruta de publicaciones.")
    parser.add_argument("--local-folder", default=str(LOCAL_FOLDER_DEFAULT), help="Ruta temporal local.")
    args = parser.parse_args()

    simulate(
        version=args.version.strip(),
        publicaciones=Path(args.publicaciones),
        local_folder=Path(args.local_folder),
    )


if __name__ == "__main__":
    main()
