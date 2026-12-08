# Elastic Stack — laboratório de estudos

Laboratório para coletar logs de acesso e erro do Nginx com Filebeat, armazená-los
no Elasticsearch e explorá-los no Kibana.

```text
Requisições HTTP → Nginx → arquivos de log → Filebeat → Elasticsearch → Kibana
                   :9000                              :9200          :5601
```

## Componentes e versões

| Componente | Versão | Função |
| --- | --- | --- |
| Elasticsearch | 8.19.26 | Armazenamento, processamento e busca dos eventos |
| Kibana | 8.19.26 | Exploração dos dados e dashboards |
| Filebeat | 8.19.26 | Coleta dos logs e integração com o módulo Nginx |
| Nginx | 1.30.8, imagem Debian Trixie | Servidor HTTP que gera os logs |

As versões ficam no arquivo `.env`. `STACK_VERSION` é compartilhada por
Elasticsearch, Kibana e pelo build do Filebeat. A série 8.19 foi escolhida para
modernizar o laboratório mantendo proximidade com os conceitos do curso.

O Compose constrói a imagem `elastic-stack/nginx-beats:8.19.26` a partir de
`nginx/Dockerfile`. Não é necessário publicar a imagem nem criar previamente a
imagem `wesleywillians/nginx-beats` usada no curso. O download do pacote Filebeat
é verificado com o SHA-512 publicado pela Elastic.

## Requisitos

- Docker Engine e plugin Docker Compose com suporte a `service_healthy`.
- Linux AMD64 ou ARM64 e acesso à internet para baixar imagens e o Filebeat.
- Como ponto de partida, reserve 4 GB de RAM e pelo menos 8 GB de disco livre
  para imagens, cache de build e dados. O consumo aumenta com os logs.
- Portas 9000, 9200 e 5601 disponíveis.
- `vm.max_map_count` de pelo menos 262144 no host Linux; confira com
  `sysctl vm.max_map_count` se o Elasticsearch reclamar dessa configuração.

Este é um ambiente de estudos: a autenticação do Elasticsearch está desativada,
as conexões usam HTTP e as portas são publicadas em todas as interfaces do host.
O par `elastic/changeme` foi mantido na configuração do Filebeat, mas não fornece
proteção com a autenticação desativada.

## Iniciar

Execute na pasta do projeto:

```bash
docker compose config --quiet
docker compose up -d --build
docker compose ps
docker compose logs -f nginx
```

Na primeira execução, aguarde a instalação dos templates, políticas, pipelines
e dashboards do Filebeat. O Nginx começa a atender após essa etapa.

| Serviço | Endereço |
| --- | --- |
| Nginx | http://localhost:9000 |
| Elasticsearch | http://localhost:9200 |
| Kibana | http://localhost:5601 |

Se estiver acessando outra máquina, substitua `localhost` pelo endereço dela.

## Inicialização e setup do Filebeat

1. O Elasticsearch inicia como um cluster de nó único. Seu healthcheck aguarda
   saúde `yellow` ou `green`, pois réplicas podem não ser alocadas em um único nó.
2. O Kibana aguarda o Elasticsearch saudável.
3. O contêiner Nginx/Filebeat aguarda ambos saudáveis. O script também verifica
   os endpoints ao reiniciar, porque `docker compose restart` não reaplica as
   condições de `depends_on`.
4. O script valida a configuração do Filebeat e consulta o UUID do cluster.
5. Executa `filebeat setup -e` somente quando necessário e grava o marcador
   `/var/lib/filebeat/.setup-complete` **após sucesso**.
6. Inicia Filebeat e Nginx. Se qualquer um encerrar, o script encerra o outro;
   `restart: unless-stopped` permite a recuperação do contêiner.

O marcador considera a versão do Filebeat, o UUID do cluster e o hash de
`filebeat.yml`. Assim, reiniciar ou recriar os contêineres com os mesmos volumes
não repete o comando de setup. Uma nova versão, uma alteração de configuração
ou um novo cluster exigem novo setup. Falhas interrompem a inicialização e não
registram o setup como concluído.

Essa verificação evita repetir o comando completo; o Filebeat continua fazendo
as verificações normais dos recursos de ingestão durante seu funcionamento.

Para reinstalar recursos removidos manualmente, como dashboards:

```bash
FILEBEAT_FORCE_SETUP=1 docker compose up -d --force-recreate nginx
docker compose logs -f nginx
```

A opção permanece no contêiner recriado. Depois de concluir, volte ao modo normal:

```bash
docker compose up -d nginx
```

## Persistência e parada

| Volume | Conteúdo |
| --- | --- |
| `elasticsearch-data` | Dados do Elasticsearch e objetos do Kibana |
| `filebeat-data` | Registro de leitura dos logs e marcador de setup |
| `nginx-logs` | Logs de acesso e erro do Nginx |

Os nomes efetivos recebem o prefixo do projeto Compose. Manter o registro do
Filebeat e os logs evita perder a posição de leitura ao recriar o contêiner.

Para parar preservando os dados:

```bash
docker compose down
```

Para iniciar novamente:

```bash
docker compose up -d
```

`docker compose down --volumes` apaga os volumes e seus dados, incluindo o
marcador de setup. Só use essa opção quando quiser zerar o laboratório.

### Dados de uma instalação anterior

A configuração anterior usava a pasta `./es01`; esta configuração usa um volume
nomeado para evitar problemas de permissão do bind mount. A pasta antiga, caso
exista, não é apagada nem importada automaticamente.

Não aponte o Elasticsearch 8 diretamente para dados da versão 7.11.2. Se precisar
preservar dados antigos, planeje uma migração pela versão 7.17 e siga o caminho
oficial de atualização. Para um laboratório novo, basta iniciar os volumes novos.

## Primeiro exercício: encontrar um erro HTTP

Gere acessos normais e um acesso a uma rota inexistente:

```bash
for i in $(seq 1 20); do curl -s -o /dev/null http://localhost:9000/; done
curl -i http://localhost:9000/rota-inexistente
```

No Kibana, abra **Discover**, selecione a data view `filebeat-*` e use o intervalo
dos últimos 15 minutos. Se a data view não existir, crie-a com esse padrão e o
campo de tempo `@timestamp`. Procure:

```text
event.dataset : "nginx.access" and http.response.status_code >= 400
```

Observe os campos `url.original`, `http.response.status_code`, `source.ip` e
`@timestamp`. O módulo Nginx usa pipelines de ingestão do Elasticsearch para
estruturar as linhas de log; Logstash não é necessário para este fluxo.

Confira também pelo terminal:

```bash
curl -s 'http://localhost:9200/_cluster/health?pretty'
curl -s 'http://localhost:9200/_cat/indices/filebeat-*?v&expand_wildcards=all'
docker compose exec nginx filebeat test config -e
docker compose exec nginx filebeat test output -e
```

## Diagnóstico

```bash
docker compose ps
docker compose logs --tail=100 es01 kibana nginx
docker compose exec nginx nginx -t
```

- **Nginx ainda indisponível:** confira se o primeiro setup terminou e se os
  serviços anteriores estão saudáveis. Dashboards podem levar alguns minutos.
- **Sem eventos no Discover:** gere acessos, confira o intervalo de tempo e a
  saída do Filebeat. Logs de erro só aparecem quando há erros para coletar.
- **Setup falhando:** confira a conexão com Elasticsearch e Kibana. A próxima
  tentativa de início repetirá o setup enquanto não houver um marcador válido.
- **Problemas de memória ou disco:** confira `docker stats`, `free -h` e `df -h`.
  O heap do Elasticsearch está fixado em 512 MB para o laboratório; esse valor
  não representa o consumo total do processo nem da stack.

## Sugestões para os próximos estudos

| Ordem | Exercício ou adição | Objetivo |
| --- | --- | --- |
| 1 | Consultas e mappings | Praticar filtros, agregações, `text`, `keyword`, datas e números |
| 2 | Dashboard próprio do Nginx | Visualizar acessos por minuto, códigos HTTP e rotas com mais erros |
| 3 | API Python ou Node.js atrás do Nginx | Produzir respostas normais, erros e atrasos controlados |
| 4 | Gerador de tráfego | Comparar períodos de carga normal e de falhas |
| 5 | Logs estruturados e correlação | Registrar duração, `request_id` e contexto da API; analisar latência |
| 6 | Personalizar ILM e praticar snapshots | Definir retenção, rollover e restauração de dados |
| 7 | Métricas com Elastic Agent ou Metricbeat | Relacionar erros com uso de CPU e memória |
| 8 | Instrumentação APM ou OpenTelemetry | Relacionar traces, duração das requisições e logs |
| 9 | Logstash em um fluxo alternativo | Praticar `grok`, `mutate`, condicionais e encaminhamento de eventos |
| 10 | Autenticação, TLS e permissões | Evoluir a configuração de acesso ao laboratório |

O Filebeat pode instalar políticas ILM padrão; o exercício é inspecioná-las e
personalizá-las. Para métricas de latência, registre os tempos no Nginx ou na API:
o formato padrão de acesso não fornece todos esses dados.

Uma etapa avançada é adicionar outros nós Elasticsearch para observar shards,
réplicas e falhas. Faça isso após dominar o fluxo atual e dimensionar a memória.

## Referências

- [Versões e suporte da Elastic](https://www.elastic.co/support/eol)
- [Filebeat 8.19: instalação e configuração](https://www.elastic.co/guide/en/beats/filebeat/8.19/filebeat-installation-configuration.html)
- [Módulo Nginx](https://www.elastic.co/docs/reference/beats/filebeat/filebeat-module-nginx)
- [Index Lifecycle Management](https://www.elastic.co/docs/manage-data/lifecycle/index-lifecycle-management)
- [Funcionamento do Logstash](https://www.elastic.co/docs/reference/logstash/how-logstash-works)
- [Imagem oficial do Nginx](https://hub.docker.com/_/nginx)
