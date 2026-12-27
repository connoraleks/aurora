# Book Worms at home, for a home server that runs containers. See README.md.
FROM node:22-alpine
WORKDIR /app
COPY *.mjs ./
RUN mkdir /data && chown node /data
USER node
ENV BOOKWORMS_DATA=/data BOOK_FOLDERS=/books NO_SETUP_PAGE=1
EXPOSE 13380
CMD ["node", "server.mjs"]
