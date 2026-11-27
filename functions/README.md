# Cloud Functions: códigos e projeção pública da vitrine

## Estrutura do Firestore

- `sellerStoreCodes/{uid}`: associação privada e estável do proprietário ao código.
- `storeCodeRegistry/{code}`: reserva privada única; contém o UID proprietário.
- `publicStores/{code}`: projeção pública allowlist (`companyName`, `description`, `whatsapp`, `logoUrl`, `coverUrl`).
- `publicStores/{code}/products/{productId}`: projeção dos campos comerciais do formulário (`name`, `description`, `price`, `stockQuantity`, `isAvailable`, `deliveryInformation`, `imageUrls`).
- `storeOrders/{sellerUid}/orders/{orderId}`: pedidos privados gravados e servidos somente pelas callable functions.
- `customerOrders/{customerUid}/orders/{storeCode_orderId}`: projeção privada allowlistada para o histórico do próprio cliente, criada e atualizada somente pelas Cloud Functions.
- `storeEmployees/{ownerUid}/members/{employeeUid}`: vínculo privado, permissões explícitas e estado de provisionamento/revogação administrados pelas Cloud Functions.
- `employeeAssignments/{employeeUid}`: associação global privada que impede uma conta de funcionário ficar ativa em mais de uma loja ao mesmo tempo.

## Papéis e permissões (claims emitidas por servidor)

O campo `users/{uid}.role` não prova autorização e nunca é usado pelas callable functions para concedê-la. O cadastro do aplicativo cria clientes; ele não pode definir custom claims.

- Proprietário: claim `owner: true`. `seller: true` continua aceito como compatibilidade legada somente quando `employee` não é `true`.
- Funcionário: claim `employee: true`, `storeCode: "XXXXXXXX"` e `permissions`, lista allowlistada de `viewProducts`, `createProducts`, `editProducts`, `deleteProducts`, `manageStock`, `viewOrders`, `updateOrderStatus` e `editBusinessProfile`.
- Cliente: o campo Firestore `role: "customer"` mantém a rota de cliente, mas não concede acesso de proprietário ou funcionário.

Claims só podem ser emitidas e revogadas por um processo confiável com Admin SDK, fora do aplicativo. As callables `addStoreEmployee`, `updateStoreEmployeePermissions` e `revokeStoreEmployee` fazem essa operação para contas existentes com e-mail confirmado, sempre após validar a claim de proprietário e a associação privada da loja. A tela Flutter não atribui claims.

### Aprovação manual de proprietário

`admin/manage-owner-claim.cjs` é uma ferramenta operacional local, não uma Cloud Function nem uma ação do aplicativo. Ela usa Application Default Credentials (ADC) já configuradas no ambiente administrativo; não contém chave de serviço e não recebe email como seletor de conta. A autorização efetiva vem das permissões IAM do principal ADC. A presença de `role: "seller"`/`"owner"` no Firestore ou uma solicitação do próprio usuário não autoriza a concessão.

Pré-requisitos ainda externos ao repositório:

1. O administrador do produto deve escolher e controlar o principal Google que fará a operação e conceder a ele, no projeto Firebase correto, somente permissões IAM suficientes para consultar usuários, atualizar custom claims e invalidar tokens de atualização. Nenhuma identidade ou permissão administrativa está configurada ou verificada neste projeto.
2. O administrador deve verificar a aprovação comercial fora do aplicativo e obter o UID exato da conta. O script consulta a conta pelo UID e, antes da confirmação final, mostra o UID, email mascarado, nome de exibição e estados da conta. O email não é usado para localizar a conta. A concessão exige conta habilitada, email verificado e ausência de `employee: true`; esses controles não substituem a aprovação administrativa. A revogação aceita qualquer conta Auth existente, mesmo desabilitada ou sem email verificado.
3. O script exige que o projeto informado seja idêntico ao `flutter.platforms.dart.projectId` local em `firebase.json`. Esse valor identifica o projeto configurado para o app, mas pode estar desatualizado e não prova qual projeto o operador pretende administrar. Não há `.firebaserc` local com alias/target separado. Antes de confirmar, o operador deve conferir o projeto no contexto administrativo e a permissão IAM; não se deve prosseguir se houver dúvida.
4. No ambiente controlado, com ADC já provisionadas e dependências de `functions` disponíveis, executar interativamente:

   ```sh
   cd functions
   node admin/manage-owner-claim.cjs grant <PROJECT_ID> <AUTH_UID>
   node admin/manage-owner-claim.cjs revoke <PROJECT_ID> <AUTH_UID>
   ```

   O operador precisa digitar a confirmação exata que inclui operação, projeto e UID. Não execute os dois comandos em sequência sem uma decisão administrativa independente. A operação `grant` mescla as claims existentes, define `owner: true` e remove a claim legada `seller`; `revoke` remove ambas e funciona mesmo para conta desabilitada ou email não verificado. As duas operações preservam e comparam as claims não relacionadas na verificação final.

O processo separa atualização de claims, invalidação de tokens de atualização e leitura de verificação. Se a gravação de claims for confirmada e uma etapa posterior falhar, o utilitário informa `PARTIALLY COMPLETED`: as claims já foram gravadas (ou já estavam no estado solicitado), mas a invalidação ou a verificação falhou. Se a solicitação de gravação retornar erro, o resultado pode ser incerto; o utilitário informa `CLAIM UPDATE OUTCOME UNKNOWN`. Em ambos os casos, não tente reverter nem repetir às cegas: confira o estado da conta no Firebase Authentication e resolva a sessão/token antes de uma nova operação. Não há rollback automático.

Como `setCustomUserClaims` substitui o mapa inteiro, a mesclagem não é atômica em relação a outros escritores. A verificação final compara claims não relacionadas, mas não detecta toda corrida: uma escrita concorrente imediatamente antes da gravação deste utilitário pode ser sobrescrita. Serializar todos os escritores de claims para o mesmo UID é obrigatório; a comparação posterior não elimina essa limitação.

O utilitário chama `revokeRefreshTokens` após a concessão ou revogação, mas isso não invalida instantaneamente um ID token já emitido: ele pode continuar sendo aceito pelas Security Rules até expirar. As regras atuais também autorizam a claim legada `seller`, por isso a revogação remove ambas. As callables existentes consultam claims do token; um token antigo pode continuar autorizando essas chamadas durante sua validade. Revogação imediata em Firestore/Storage requer um marcador de revogação consultado pelas regras e pelas Functions, fora desta etapa; as regras remotas não foram modificadas.

Não foi executada concessão ou revogação neste trabalho. O processo só poderá ser usado após provisionar e validar o principal IAM/ADC; nenhum usuário foi promovido automaticamente.

`functions/.firebaseignore` contém `admin/**` para excluir a ferramenta do código das Functions. Como não foi executado empacotamento nem deploy, a exclusão efetiva no artefato de deploy permanece não verificada.

`addStoreEmployee` não cria contas nem envia email: o proprietário informa o email de uma conta Auth existente e confirmada e escolhe explicitamente as permissões. A aceitação de uma nova conta ou o envio automatizado de convites exige um fluxo de identidade/email separado e ainda não está configurado. `employeeAssignments/{uid}` reserva atomicamente a associação exclusiva enquanto o vínculo é provisionado. Funcionários só ficam ativos após a claim e os registros privados serem preparados; falhas de provisionamento permanecem sem autorização. A revogação primeiro desativa os registros, que são validados junto das claims por funções de pedidos, e depois remove claims e invalida tokens de atualização.

`requestStoreCode` exige claim de proprietário, gera o código no servidor e grava associação, reserva e documento público inicial numa transação. A função não usa `users/{uid}.role` como autorização.

As funções de sincronização copiam somente os campos allowlistados dos documentos privados atuais. O UID, email, perfil completo, pedidos e dados de clientes não são copiados para `publicStores`. O código Flutter não grava na reserva, no mapeamento privado ou na projeção; a proteção efetiva contra gravação direta só existe depois de as regras do Firestore serem revisadas e implantadas.

## Antes de permitir acesso público

1. Provisionar e validar o principal administrativo IAM/ADC e executar a aprovação manual documentada acima para cada proprietário. A ferramenta migra `seller` para `owner` no momento da aprovação; confirmar previamente a conta e o projeto. Claims de funcionários podem ser provisionadas pelas callables descritas acima, depois que as funções forem implantadas.
2. Revisar e versionar regras do Firestore para bloquear escrita do cliente em `sellerStoreCodes`, `storeCodeRegistry` e `publicStores`; liberar leitura somente da projeção e subcoleção pública; preservar os controles de proprietário em `users/{uid}`. Não publicar regras sem revisão.
   Antes disso, inspecionar/remover qualquer documento legado em `publicStores` que contenha `sellerUid`; o resolver antigo esperava esse campo e a leitura de documentos legados poderia expor o UID.
3. Decidir se `whatsapp`, estoque e preços devem ser públicos; esses campos são deliberadamente incluídos no allowlist da vitrine atual.
4. Configurar o projeto Firebase/Google Cloud com cobrança Blaze, APIs/permissões de build exigidas e Firebase CLI. A configuração e implantação remotas não foram executadas.
5. Configurar a região das Functions para compatibilidade com a localização do Firestore, instalar dependências e compilar/emular antes de implantação.

O código público só poderá ser considerado acessível quando as funções estiverem implantadas e as regras revisadas permitirem a leitura da projeção. As leituras negadas continuam sendo mostradas como erro na tela.

## Pedidos (sem pagamento)

`createStoreOrder` aceita somente o código público e pares de ID/quantidade. A função resolve o proprietário pelo registro privado, lê produtos e perfil comercial originais com Admin SDK, valida disponibilidade/estoque/preço/WhatsApp e grava `storeOrders/{sellerUid}/orders/{orderId}` com o UID autenticado, nome/código da loja, itens e preços unitários/subtotais do momento, total BRL, `createdAt` e status inicial `received`. Não aceita UID, preço ou total do cliente e não altera estoque nem registra pagamento. A mesma transação cria uma projeção sem UID em `customerOrders/{customerUid}/orders/{storeCode_orderId}`.

`syncCustomerOrderHistory` deriva o cliente exclusivamente do token e prepara a projeção dos até 100 pedidos mais recentes encontrados por consulta de grupo `orders`, filtrando apenas o caminho oficial `storeOrders/{sellerUid}/orders/{orderId}`. A função deixa projeções existentes intactas para não substituir status recente por um snapshot antigo. `updateSellerOrderStatus` sincroniza o status também na projeção. O Flutter lê somente `customerOrders/{uid autenticado}/orders` via snapshots do Firestore; a identidade não vem de parâmetro de rota.

A consulta de preparação requer o índice de grupo de coleção `orders` por `customerUid` ascendente e `createdAt` descendente, declarado em `firestore.indexes.json` e referenciado localmente em `firebase.json`. Esse arquivo ainda precisa ser implantado no projeto Firebase. As regras também precisam negar toda gravação direta de clientes nas coleções `storeOrders` e `customerOrders`, negar leitura cruzada e permitir somente leitura autenticada do próprio caminho `customerOrders/{uid}/orders/{orderId}`. Admin SDK nas Functions não substitui essas regras para o aplicativo.

`listSellerOrders` e `updateSellerOrderStatus` derivam o proprietário da claim do token: proprietário usa o próprio UID; funcionário precisa da permissão correspondente e código público associado no registro privado. O cliente não envia UID. A listagem retorna no máximo 100 pedidos e omite o UID do cliente. As transições são validadas no servidor: `received` → `preparing`/`canceled`, `preparing` → `shipped`/`canceled`, `shipped` → `completed`.

As funções que recebem pedidos também conferem o vínculo ativo em `storeEmployees/{ownerUid}/members/{employeeUid}` e em `employeeAssignments/{employeeUid}`, além das claims. A reserva global impede que a mesma conta tenha vínculo ativo com mais de uma loja. A revogação bloqueia essas callables pelo estado do vínculo antes de terminar a limpeza das claims. Regras de Firestore/Storage ainda precisam negar acesso direto aos documentos `storeEmployees` e `employeeAssignments` e validar a loja e as permissões para cada operação direta de produto/perfil; a tela de funcionários e as claims, isoladamente, não liberam esses acessos. O fluxo de produtos e perfil do funcionário continua indisponível até essa adaptação.

O aplicativo só exibe Pedidos para funcionários com `viewOrders`; a ação de status também exige `updateOrderStatus`. A tela e as claims não substituem as verificações das callable functions. Os fluxos atuais de produtos e perfil usam `users/{uid}` diretamente e continuam restritos ao proprietário até existir uma adaptação segura para resolver e autorizar a loja do funcionário. As regras do Firestore precisam negar toda leitura/escrita direta de clientes em `storeOrders` e negar gravação direta em `customerOrders`, além de permitir leitura somente no caminho do UID autenticado.

Antes de habilitar funcionários para produtos, estoque, perfil ou Storage, as regras precisam reconhecer uma associação de funcionário emitida pelo servidor e restringir cada operação ao código da loja autorizado. Os fluxos atuais desses dados não têm essa adaptação; somente a consulta e atualização de pedidos resolvem a loja e a permissão nas Functions.

As regras do Firestore/Storage devem consultar também o estado de `employeeAssignments/{uid}` ao validar claims, pois tokens já emitidos podem continuar válidos até expirarem mesmo após a invalidação dos tokens de atualização. As callables de pedidos fazem essa validação no servidor; as regras remotas não foram revisadas nesta etapa.

Não há neste projeto processo de emissão das claims, regras de Firestore/Storage versionadas ou implantação das funções verificada. A estrutura local não representa uma autorização pronta para produção.
