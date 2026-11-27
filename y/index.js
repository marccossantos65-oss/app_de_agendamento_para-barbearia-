const {setGlobalOptions} = require("firebase-functions");
const {onRequest} = require("firebase-functions/https");
const logger = require("firebase-functions/logger");

// Limita os containers para evitar custos inesperados
setGlobalOptions({ maxInstances: 10 });

exports.testeConexao = onRequest((request, response) => {
  logger.info("Log de teste executado!", {structuredData: true});
  response.send("Olá do Firebase! A configuração deu certo, Marquinhos.");
});