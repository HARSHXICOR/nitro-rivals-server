FROM debian:bookworm-slim
ARG GODOT=4.8-stable
RUN apt-get update && apt-get install -y --no-install-recommends curl unzip ca-certificates libfontconfig1 && rm -rf /var/lib/apt/lists/* \
 && A=$(uname -m | sed 's/aarch64/arm64/') \
 && curl -fsSL -o /tmp/g.zip https://github.com/godotengine/godot/releases/download/$GODOT/Godot_v${GODOT}_linux.$A.zip \
 && unzip -q /tmp/g.zip -d /tmp && mv /tmp/Godot_v${GODOT}_linux.$A /usr/local/bin/godot && rm /tmp/g.zip
RUN useradd -m app
WORKDIR /home/app/game
COPY . .
RUN chown -R app /home/app
USER app
RUN godot --headless --path . --import
CMD ["godot","--headless","--path","."]
