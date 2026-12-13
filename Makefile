APP := build/Acrobat\ 离线启动.app
FLAGS := -fobjc-arc -Os -Wall -Wno-deprecated-declarations -mmacosx-version-min=13.0
FRAMEWORKS := -framework AppKit -framework UniformTypeIdentifiers -framework Carbon -framework ServiceManagement

.PHONY: all install test clean $(APP)
all: $(APP)

build:
	mkdir -p build

build/DrawIcon: Tools/DrawIcon.m | build
	/usr/bin/clang $(FLAGS) -framework AppKit "$<" -o "$@"

build/Offline.icns: build/DrawIcon
	mkdir -p build/Offline.iconset
	./build/DrawIcon build/Offline.iconset
	/usr/bin/iconutil -c icns build/Offline.iconset -o "$@"

build/OfflinePDF: Sources/Launcher.m Sources/Guard.h Makefile | build
	/usr/bin/clang $(FLAGS) $(FRAMEWORKS) "$<" -o "$@"

$(APP): build/OfflinePDF build/Offline.icns Resources/Info.plist
	/usr/bin/plutil -lint Resources/Info.plist
	mkdir -p "$@/Contents/MacOS" "$@/Contents/Resources"
	cp Resources/Info.plist "$@/Contents/"
	cp build/OfflinePDF "$@/Contents/MacOS/"
	cp build/Offline.icns "$@/Contents/Resources/"
	/usr/bin/codesign --force --sign - --timestamp=none "$@"
	/usr/bin/codesign --verify --strict --deep "$@"

install: $(APP)
	@set -eu; \
	app="$<"; dest="$${HOME:?}/Applications/$${app##*/}"; \
	mkdir -p "$$HOME/Applications"; \
	mkdir "$$dest" || { echo "无法新建 $$dest，已有的文件不会被覆盖。" >&2; exit 1; }; \
	/usr/bin/ditto "$<" "$$dest"; \
	/usr/bin/codesign --verify --strict --deep "$$dest"; \
	echo "已安装到 $$dest"

test: all
	sh Tests/run.sh

clean:
	rm -rf build
