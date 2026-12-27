# Bizsmith base image.
#
# Thin layer over the official Frappe/ERPNext v16 image. Adds only the apps
# upstream does not ship. agency_core holds the app-tile branding and the
# idempotent post_model_sync patch that re-asserts the module declutter after
# every migrate — without it there is no Bizsmith.
#
# Every app ref is a build-arg. CI resolves the latest upstream tag for each
# release-tracked app at build time (see .github/workflows/build.yml), so a
# scheduled run picks up new upstream versions without a manual edit. The
# defaults below are the tags as of 2026-12-10; they only matter for a local
# `docker build` with no args.
#
# telephony, white_label and agency_core track a branch tip rather than a
# release tag, so they float by construction.
ARG BASE_TAG=v16.63.0
FROM frappe/erpnext:${BASE_TAG}

ARG HRMS_TAG=v16.60.3
ARG CRM_TAG=v16.8.0
ARG HELPDESK_TAG=v16.3.0
ARG TELEPHONY_REF=develop
ARG WHITE_LABEL_REF=main
ARG AGENCY_CORE_REF=main

ARG CACHEBUST=3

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
 && bench get-app --branch ${AGENCY_CORE_REF} https://github.com/ramananbuilds/agency_core \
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