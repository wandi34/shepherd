.PHONY: build app run test install cli clean

build:            ## Debug build of the package
	swift build

test:             ## Run unit tests
	swift test

app:              ## Build build/Shepherd.app (release)
	./scripts/build-app.sh release

run: app          ## Build and launch the app
	open build/Shepherd.app

install: app      ## Copy the app to ~/Applications
	mkdir -p ~/Applications
	rm -rf ~/Applications/Shepherd.app
	cp -R build/Shepherd.app ~/Applications/
	@echo "Installed ~/Applications/Shepherd.app"

cli:              ## Link the CLI to /usr/local/bin/shepherd (after make install)
	ln -sf ~/Applications/Shepherd.app/Contents/MacOS/Shepherd /usr/local/bin/shepherd

clean:
	rm -rf .build build
