# BizSmith base image.
#
# Thin layer over the official Frappe/ERPNext v16 image. Adds only the apps
# upstream does not ship:
#   - white_label (source of truth for customer-facing branding, server-rendered
#     login logo & Desk splash, profile/app switcher filtering, SPA overrides,
#     initial SPA <title>, and sanctioned printview whitelist override)
#   - agency_core (optional legacy companion retained by default for existing
#     deployed sites: holds print_fix.py, spa_title.py, and the one-time/
#     post_model_sync workspace declutter patch. Branding itself no longer
#     depends on agency_core; set INCLUDE_AGENCY_CORE=false for clean staging
#     builds once sites no longer list agency_core in installed apps.)
#
# Every app ref is a build-arg. CI resolves the latest upstream tag for each
# release-tracked app at build time (see .github/workflows/build.yml). The
# defaults below are the tags as of 2026-12-10; they only matter for a local
# `docker build` with no args.
ARG BASE_TAG=v16.64.1
FROM frappe/erpnext:${BASE_TAG}
ARG BASE_TAG

ARG HRMS_TAG=v16.62.0
ARG CRM_TAG=v16.10.0
ARG HELPDESK_TAG=v16.4.0
ARG TELEPHONY_REF=develop
ARG WHITE_LABEL_REF=main
ARG AGENCY_CORE_REF=main
ARG INCLUDE_AGENCY_CORE=false

ARG CACHEBUST=5

USER frappe
WORKDIR /home/frappe/frappe-bench

# helpdesk's desk frontend imports socketio_port from sites/common_site_config.json
# at build time; the official image ships that file as {}. The runtime
# configurator overwrites it, so this only has to satisfy the bundler.
RUN printf '%s' '{"socketio_port": 9000}' > sites/common_site_config.json

RUN echo "CACHEBUST=${CACHEBUST}" && bench get-app --branch ${HRMS_TAG} https://github.com/frappe/hrms \
 && bench get-app --branch ${CRM_TAG} https://github.com/frappe/crm \
 && bench get-app --branch ${HELPDESK_TAG} https://github.com/frappe/helpdesk \
 && bench get-app --branch ${TELEPHONY_REF} https://github.com/frappe/telephony \
 && bench get-app --branch ${WHITE_LABEL_REF} https://github.com/ramananbuilds/Frappe-White-Label \
 && if [ "${INCLUDE_AGENCY_CORE}" = "true" ]; then \
      bench get-app --branch ${AGENCY_CORE_REF} https://github.com/ramananbuilds/agency_core; \
    else \
      echo "Skipping agency_core (INCLUDE_AGENCY_CORE=${INCLUDE_AGENCY_CORE})"; \
    fi \
 && { \
      echo "base_tag=${BASE_TAG}"; \
      echo "frappe=$(./env/bin/python -c 'import frappe; print(frappe.__version__)' 2>/dev/null || echo unknown)"; \
      echo "erpnext=$(./env/bin/python -c 'import erpnext; print(erpnext.__version__)' 2>/dev/null || echo unknown)"; \
      echo "hrms=$(git -C apps/hrms rev-parse HEAD 2>/dev/null || echo unknown)"; \
      echo "crm=$(git -C apps/crm rev-parse HEAD 2>/dev/null || echo unknown)"; \
      echo "helpdesk=$(git -C apps/helpdesk rev-parse HEAD 2>/dev/null || echo unknown)"; \
      echo "telephony=$(git -C apps/telephony rev-parse HEAD 2>/dev/null || echo unknown)"; \
      echo "white_label=$(git -C apps/white_label rev-parse HEAD 2>/dev/null || echo unknown)"; \
      if [ -d apps/agency_core ]; then \
        echo "agency_core=$(git -C apps/agency_core rev-parse HEAD 2>/dev/null || echo unknown)"; \
      else \
        echo "agency_core=omitted"; \
      fi; \
    } > /home/frappe/frappe-bench/BUILD_VERSIONS.txt \
 && bench build \
 && cp -a sites/assets/. assets/ \
 && rm -rf sites/assets

# bench build MUST run without --app: with --app, assets.json lists only the
# named apps, so frappe/erpnext bundles fall back to bare paths (404) and every
# website page renders unstyled.
#
# The copy into assets/ is required, not redundant: at runtime the `sites`
# volume shadows this image directory and supplies sites/assets as a symlink to
# /home/frappe/frappe-bench/assets, so assets/ is what nginx actually serves.
# Use cp -a, not cp -r, to preserve the per-app symlinks instead of
# dereferencing them into copies of each app's entire public/ tree.
