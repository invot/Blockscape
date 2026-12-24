# Reproduce the offline Windows smoke

Run in Git Bash from the repository with the matching export templates installed. The first export uses the shipping preset. The second sets the test scene as main and includes its dependencies in a disposable copy because the release player disables scene overrides. Both run from a game directory outside the import project with private profiles. This changes no desktop files. The process still has OS-level read permissions on the host. The project copy contains no input art directory.

```bash
template_root="$(cygpath -u "$APPDATA")/Godot/export_templates"
set -e
engine="$(bash scripts/godot.sh)"
root="$PWD"
mkdir -p build
out="$root/build/clean-rb1-$(date +%s)"
echo "$out" >build/c1cleanpath
export APPDATA="$(cygpath -w "$out/profile")"
mkdir -p "$out/project/tests/acceptance/road_building" "$out/game"
touch "$out/.gdignore"
cp -r core assets data systems ui scenes music project.godot export_presets.cfg "$out/project/"
cp -r tests/acceptance/road_building/rb1 "$out/project/tests/acceptance/road_building/"
mkdir "$out/project/tests/acceptance/road_building/rb0"
cp tests/acceptance/road_building/rb0/district.gd* "$out/project/tests/acceptance/road_building/rb0/"
templates="$(cygpath -u "$APPDATA")/Godot/export_templates/4.8.beta3"
mkdir -p "$templates"
cp "$template_root"/4.8.beta3/windows_release_x86_64*.exe "$templates/"
cd "$out/project"
export USERPROFILE="$(cygpath -w "$out")" HOME="$out"
unset OneDrive OneDriveConsumer
"$engine" --headless --path . --import >../import.log 2>&1
"$engine" --headless --path . --export-release "Windows Desktop" ../game/Blockscape.exe >../export.log 2>&1
cd ../game
./Blockscape.exe --log-file "$(cygpath -m "$out")"/release.log --quit-after 80 -- --dev >../game.log 2>&1
cd ../project
sed -i 's|^run/main_scene=.*|run/main_scene="res://tests/acceptance/road_building/rb1/board.tscn"|' project.godot
sed -i 's/shots\/\*,tests\/\*,dev\/\*/shots\/*,dev\/*/' export_presets.cfg
"$engine" --headless --path . --export-release "Windows Desktop" ../game/Board.exe >../export-board.log 2>&1
cd ../game
./Board.exe --log-file "$(cygpath -m "$out")"/window.log --quit-after 480 -- --dev >../board.log 2>&1
if grep -Ei 'ERROR:|SCRIPT ERROR' ../*.log; then exit 1; fi
if grep -E 'offline/bake_surfaces|road_building/proof/swatches/|tests/acceptance/' ../export.log; then exit 1; fi
shots="$out/profile/Godot/app_userdata/Blockscape"
for f in preview applied undo district tapers skew angled corner walk arrival moved ring kerb slope restored reload; do
	test -s "$shots/rb1_$f.jpg"
done
echo "PASS 16 release captures under $shots"
```
