# Resources folder

This folder organizes app media assets used by the camera UI.

- Sounds go in `Resources/Sounds/`
- Optional custom sound icons go in the asset catalog under the `SoundIcons` folder or in `Resources/Icons/` as documentation assets.

## Naming convention

Each sound has a stable ID. Use the ID in both the sound file name and the icon name.

- Sound file: `snd_<id>.<ext>` (e.g., `snd_dog-bark.mp3`)
- Icon asset name: `ic_<id>` (e.g., `ic_dog-bark`)

Where `<id>` is kebab-case (lowercase, hyphen-separated) like `cat-meow`, `duck-quack`, `whistle`.

If an icon is not yet available as an asset, you may specify an SF Symbol in code for that sound's placeholder. See `SoundLibrary.swift` for how icons can be `.asset("ic_<id>")` or `.symbol("sf.symbol.name")`.

## Adding a new sound

1) Place the audio in `Resources/Sounds/` named `snd_<id>.<ext>`.
2) Add the file to the Xcode target (make sure the main app target checkbox is ON).
3) Add a raster/PDF icon into the `Assets.xcassets` under a new folder "SoundIcons", name the image set `ic_<id>`.
4) Register the new sound in `SoundLibrary.all` mapping the `id` to its `file` and `icon`.

## Supported formats

- Recommended: `mp3`, `wav`, or `caf`.
- Keep file sizes small for faster app launch.
