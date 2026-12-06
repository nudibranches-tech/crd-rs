//! Pin the group/version/kind each generated type is bound to.

use kube::Resource;

fn gvk<K: Resource<DynamicType = ()>>() -> (String, String, String) {
    (
        K::group(&()).to_string(),
        K::version(&()).to_string(),
        K::kind(&()).to_string(),
    )
}

#[test]
fn kinds_bind_to_kafka_strimzi_io_v1() {
    let expect = |k: &str| {
        (
            "kafka.strimzi.io".to_string(),
            "v1".to_string(),
            k.to_string(),
        )
    };
    assert_eq!(gvk::<crd_rs_strimzi::kafka::Kafka>(), expect("Kafka"));
    assert_eq!(
        gvk::<crd_rs_strimzi::kafka_node_pool::KafkaNodePool>(),
        expect("KafkaNodePool")
    );
    assert_eq!(
        gvk::<crd_rs_strimzi::kafka_topic::KafkaTopic>(),
        expect("KafkaTopic")
    );
    assert_eq!(
        gvk::<crd_rs_strimzi::kafka_connect::KafkaConnect>(),
        expect("KafkaConnect")
    );
    assert_eq!(
        gvk::<crd_rs_strimzi::kafka_connector::KafkaConnector>(),
        expect("KafkaConnector")
    );
}
