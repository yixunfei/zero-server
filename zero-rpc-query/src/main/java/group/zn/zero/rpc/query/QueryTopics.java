package group.zn.zero.rpc.query;

import group.zn.zero.rpc.kafka.KafkaRpcSettings;
import group.zn.zero.rpc.kafka.KafkaRpcTopicResolver;
import group.zn.zero.rpc.kafka.KafkaRpcTopics;
import java.util.List;

/** 固定查询样本只声明请求主题；启动预算和Admin生命周期复用通用Kafka实现。 @author zn */
final class QueryTopics {
    private QueryTopics() { }
    static void prepare(final QuerySettings config, final KafkaRpcSettings settings) {
        String request = new KafkaRpcTopicResolver(config.namespace()).requestTopic("prototype.query:v1");
        KafkaRpcTopics.prepare(config.clientProperties(), List.of(request), settings.replyTopic(),
                config.options().connection().startupTimeoutMillis(), config.options().closeMillis(), 16384);
    }
}
