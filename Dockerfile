FROM chatwoot/chatwoot:v4.21.0-ce@sha256:baaa2d101bfbfcb2845fb09f88d263d0b66337555c23e366a2eb681bd51012e5 AS app-source
LABEL org.opencontainers.image.title="GV Connect — Gentle Vanguard / Chatwoot Community" \
      org.opencontainers.image.source="https://github.com/chatwoot/chatwoot" \
      org.opencontainers.image.revision="75a09870f9df4f885a09608ade7b6d524aa57c5a"
COPY overlay/vueapp.html.erb /app/app/views/layouts/vueapp.html.erb
COPY scripts/provision.rb /app/gv/provision.rb
COPY scripts/apply-brand.rb /app/gv/apply-brand.rb
COPY scripts/provision-bridge.rb /app/gv/provision-bridge.rb
COPY scripts/check-handoff.rb /app/gv/check-handoff.rb
COPY overlay/gv_bot_handoff_guard.rb /app/config/initializers/gv_bot_handoff_guard.rb
COPY overlay/gv_meta_signature_guard.rb /app/config/initializers/gv_meta_signature_guard.rb
COPY overlay/gv_password_recovery.rb /app/config/initializers/gv_password_recovery.rb
COPY overlay/gv_pilot_mail.rb /app/config/initializers/gv_pilot_mail.rb
COPY scripts/check-meta-signature.rb /app/gv/check-meta-signature.rb
COPY scripts/provision-customer.rb /app/gv/provision-customer.rb
COPY overlay/gv_assist.rb /app/gv/assist.rb
COPY overlay/gv_guide.rb overlay/gv_local.rb /app/gv/
COPY overlay/gv_assist_controller.rb /app/config/initializers/gv_assist_controller.rb
COPY overlay/gv_assist_job.rb /app/gv/assist_job.rb
COPY scripts/check-assist.rb /app/gv/check-assist.rb
COPY scripts/register-bot.rb /app/gv/register-bot.rb
COPY scripts/provision-qa.rb /app/gv/provision-qa.rb
COPY scripts/check-simulation.rb /app/gv/check-simulation.rb

COPY overlay/gv_whatsapp_config_encryption.rb /app/config/initializers/gv_whatsapp_config_encryption.rb

COPY overlay/gv_strict_encryption.rb /app/config/initializers/gv_strict_encryption.rb
COPY scripts/migrate-credentials.rb /app/gv/migrate-credentials.rb

COPY overlay/gv_whatsapp_graph.rb /app/config/initializers/gv_whatsapp_graph.rb
COPY overlay/gv_recipient_aliases.rb /app/config/initializers/gv_whatsapp_recipient_aliases.rb
COPY overlay/gv_llm_protocol_compatibility.rb /app/config/initializers/gv_llm_protocol_compatibility.rb
COPY build/apply-runtime-fixes.rb /tmp/gv-apply-runtime-fixes.rb
RUN ruby /tmp/gv-apply-runtime-fixes.rb

# Public, immutable bases and versioned lockfiles: no local candidate images required.
FROM ruby@sha256:3af758c1d12f4eb19bd17502f489eadea68849810d609a4cf700ae323934b3ea AS dependencies
RUN apk add --no-cache build-base git vips-dev postgresql-dev yaml-dev zlib-dev rust cargo clang-dev
WORKDIR /app
ENV BUNDLE_PATH=/gems BUNDLE_WITHOUT=development:test BUNDLER_VERSION=2.6.9 \
    BUNDLE_FORCE_RUBY_PLATFORM=true BUNDLE_DEPLOYMENT=true BUNDLE_FROZEN=true
COPY --from=app-source /gems /gems
COPY deploy/locked/Gemfile ./Gemfile
COPY deploy/locked/Gemfile.lock ./Gemfile.lock
RUN bundle install --jobs 4 --retry 3 && BUNDLE_DEPLOYMENT=false bundle clean --force

FROM ruby@sha256:3af758c1d12f4eb19bd17502f489eadea68849810d609a4cf700ae323934b3ea AS runtime
RUN apk add --no-cache vips imagemagick postgresql-client tzdata openssl git libstdc++ zlib \
    && mkdir -p /app/log /app/tmp/pids /app/tmp/cache /app/storage
WORKDIR /app
ENV BUNDLE_PATH=/gems BUNDLE_WITHOUT=development:test BUNDLER_VERSION=2.6.9 \
    BUNDLE_FORCE_RUBY_PLATFORM=true BUNDLE_DEPLOYMENT=true BUNDLE_FROZEN=true \
    GEM_PATH=/gems/ruby/3.4.0:/usr/local/bundle:/usr/local/lib/ruby/gems/3.4.0 \
    RAILS_ENV=production NODE_ENV=production EXECJS_RUNTIME=Disabled \
    RAILS_SERVE_STATIC_FILES=true VIPS_BLOCK_UNTRUSTED=1 CW_EDITION=ce
COPY --from=dependencies /gems /gems
COPY --from=dependencies /app/Gemfile /app/Gemfile.lock ./
COPY build/replace-default-json.rb /tmp/gv-replace-default-json.rb
RUN ruby /tmp/gv-replace-default-json.rb && ruby -rjson -e 'abort unless JSON::VERSION == "2.21.2"'
COPY --from=app-source /app/app ./app
COPY --from=app-source /app/bin ./bin
COPY --from=app-source /app/config ./config
COPY --from=app-source /app/db ./db
COPY --from=app-source /app/docker ./docker
COPY --from=app-source /app/gv ./gv
COPY --from=app-source /app/lib ./lib
COPY --from=app-source /app/public ./public
COPY --from=app-source /app/theme ./theme
COPY --from=app-source /app/vendor ./vendor
COPY --from=app-source /app/swagger ./swagger
COPY --from=app-source /app/.git_sha /app/LICENSE /app/Rakefile /app/config.ru /app/VERSION_CW /app/VERSION_CWCTL ./
RUN bundle check && bundle exec ruby -rjson -rgrpc -rvips -e 'abort "Unexpected source" unless File.read(".git_sha").strip == "75a09870f9df4f885a09608ade7b6d524aa57c5a"; abort "Unexpected JSON" unless JSON::VERSION == "2.21.2"; puts({grpc: GRPC::VERSION, vips: Vips.version_string}.to_json)'
COPY build/check-image-processing.rb /tmp/gv-check-image-processing.rb
RUN bundle exec ruby /tmp/gv-check-image-processing.rb

FROM node@sha256:44fce696f38ba8c987c4db89954051000bbd05ffd8d8659ba15ed4a8602e937f AS node
FROM runtime AS assets
COPY --from=node /usr/local/bin/node /usr/local/bin/node
COPY --from=node /usr/local/lib/node_modules /usr/local/lib/node_modules
RUN ln -s /usr/local/lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm \
    && npm install --global pnpm@10.2.0
COPY --from=app-source /app /app
COPY --from=dependencies /app/Gemfile /app/Gemfile.lock ./
COPY deploy/locked/package.json ./package.json
COPY deploy/locked/pnpm-lock.yaml ./pnpm-lock.yaml
COPY build/emitted-modules.mjs ./gv-emitted-modules.mjs
ENV CI=true HUSKY=0 NODE_OPTIONS=--max-old-space-size=4096
RUN node -e 'const fs=require("node:fs"); for(const [file,name] of [["vite.config.ts","app"],["vite.lib.config.ts","sdk"]]) { let s=fs.readFileSync(file,"utf8"); if(!s.includes("plugins: ["))throw new Error("Unknown Vite config"); if(name==="sdk") {if(!s.includes("export default defineConfig({"))throw new Error("Unknown SDK config"); s=s.replace("export default defineConfig({","export default defineConfig({ publicDir: false,");} fs.writeFileSync(file,"import inventory from \"./gv-emitted-modules.mjs\";\n"+s.replace("plugins: [",`plugins: [inventory("${name}"),`)); } if(require("node:crypto").createHash("sha256").update(fs.readFileSync("vitest.config.ts")).digest("hex")!=="4bbe2ef9aaa8f901849d7d6ecbc16246de3f986c292695f6e0da55a3e6e7f516")throw new Error("Unexpected Vitest config");'
RUN node -e 'const fs=require("node:fs"),file="package.json",p=JSON.parse(fs.readFileSync(file)); if(p.scripts?.prepare!=="husky install")throw new Error("Unknown source prepare hook"); delete p.scripts.prepare; p.pnpm.onlyBuiltDependencies=["esbuild","vue-demi"]; p.pnpm.ignoredBuiltDependencies=["core-js"]; fs.writeFileSync(file,JSON.stringify(p,null,2));'
RUN pnpm install --frozen-lockfile
# Container-only fixture: dependencies and dashboard alias belong to the upstream checkout.
COPY build/i18n-compatibility.spec.ts.fixture ./app/javascript/shared/helpers/specs/gvI18nCompatibility.spec.ts
RUN mkdir -p /audit && NODE_ENV=test pnpm exec vitest run app/javascript/shared/helpers/specs/MessageFormatter.spec.js app/javascript/shared/helpers/specs/sanitizeData.spec.js app/javascript/shared/helpers/specs/gvI18nCompatibility.spec.ts app/javascript/dashboard/i18n/specs/index.spec.js app/javascript/shared/composables/specs/useMessageFormatter.spec.js --maxWorkers 1 --no-file-parallelism --reporter=default --reporter=json --outputFile=/audit/frontend-tests.json
# Replace only generated image outputs; never merge stale hashed executable assets.
RUN ruby -rfileutils -e '%w[/app/public/vite /app/public/packs /app/public/assets].each { |path| FileUtils.rm_rf(path) }'
RUN GV_BUILD_ONLY=true SECRET_KEY_BASE=precompile_placeholder RAILS_LOG_TO_STDOUT=enabled bundle exec rake assets:precompile
COPY scripts/check-static-artifacts.rb /tmp/check-static-artifacts.rb
RUN ruby /tmp/check-static-artifacts.rb

FROM runtime
RUN ruby -rfileutils -e '%w[/app/public/vite /app/public/packs /app/public/assets].each { |path| FileUtils.rm_rf(path) }'
COPY --from=assets /app/public /app/public
COPY overlay/public/gv/ /app/public/gv/
COPY --from=assets /audit /app/gv/build-evidence
COPY deploy/locked/package.json ./package.json
LABEL org.opencontainers.image.title="GV Connect — Gentle Vanguard / Chatwoot Community" \
      org.opencontainers.image.source="https://github.com/chatwoot/chatwoot" \
      org.opencontainers.image.revision="75a09870f9df4f885a09608ade7b6d524aa57c5a"
EXPOSE 3000
