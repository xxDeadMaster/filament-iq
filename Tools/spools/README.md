# Spool and bottle pictures

These scripts drew the pictures in `FilamentIQ/Resources/Spools` with Blender's Python module (`pip install bpy`).

1. `python spool.py "$(python app.py)"` and `python bottle_run.py "$(python appb.py)"` render each fill level with black and with white material into `app/`.
2. `python pack.py <folder>` crops them. It saves the black version as `base`, and the difference between white and black as `light`.

The app colors only `light` and adds it to `base`, so one set of pictures works for every color.
