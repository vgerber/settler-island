# The web client image: nginx with the Godot web export baked in.
# The export is prepared outside (tools/web_build.sh --no-serve, or the build workflow), then from the repo root:
#   docker build -f deploy/settlers-island/web.Dockerfile --build-context export=.build/web -t settlers-island-web .
FROM nginx:alpine
COPY deploy/settlers-island/nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=export . /usr/share/nginx/html
