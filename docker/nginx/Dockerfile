FROM nginx:1.30.8-alpine

RUN apk del \
      nginx-module-acme \
      nginx-module-geoip \
      nginx-module-image-filter \
      nginx-module-njs \
      nginx-module-xslt \
 && apk upgrade --no-cache --ignore nginx