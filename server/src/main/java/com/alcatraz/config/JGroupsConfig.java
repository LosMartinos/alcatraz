package com.alcatraz.config;

import org.jgroups.JChannel;
import org.jgroups.conf.XmlConfigurator;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.core.io.ClassPathResource;

import java.net.InetAddress;
import java.net.NetworkInterface;
import java.util.ArrayList;
import java.util.List;

@Configuration
public class JGroupsConfig {
    /**
     * Creates the TCP/TCPPING channel using the configured addresses and timeouts.
     *
     * @param bindAddress local cluster address
     * @param port local cluster port
     * @param peers static cluster host list
     * @param failureTimeout failure-detection timeout in milliseconds
     * @param timeout timeout in milliseconds
     * @param server1 first server address from network.properties, or empty
     * @param server2 second server address from network.properties, or empty
     * @return configured cluster channel
     */
    @Bean
    public JChannel jChannel(
            @Value("${alcatraz.cluster.bind-address}") String bindAddress,
            @Value("${alcatraz.cluster.port}") int port,
            @Value("${alcatraz.cluster.peers}") String peers,
            @Value("${alcatraz.cluster.failure-timeout-ms}") long failureTimeout,
            @Value("${alcatraz.cluster.timeout-ms}") long timeout,
            @Value("${server1:}") String server1,
            @Value("${server2:}") String server2) throws Exception {
        String localAddress = bindAddress;
        String hosts = peers;
        if (!server1.isBlank() || !server2.isBlank()) {
            if (server1.isBlank() || server2.isBlank()) {
                throw new IllegalArgumentException("network.properties needs both server1 and server2");
            }
            localAddress = ownAddress(bindAddress, server1.trim(), server2.trim());
            hosts = server1.trim() + "[" + port + "]," + server2.trim() + "[" + port + "]";
        }
        // Allow two 1-second heartbeat intervals and 1.5 seconds to verify suspicion.
        if (failureTimeout < 2000 || timeout <= failureTimeout + 3500) {
            throw new IllegalArgumentException("Cluster timeout must exceed failure timeout by more than 3500 ms");
        }
        try (var input = new ClassPathResource("jgroups-tcp.xml").getInputStream()) {
            var config = XmlConfigurator.getInstance(input);
            for (var protocol : config.getProtocolStack()) {
                var properties = protocol.getProperties();
                switch (protocol.getProtocolName()) {
                    case "TCP" -> {
                        properties.put("bind_addr", localAddress);
                        properties.put("bind_port", Integer.toString(port));
                    }
                    case "TCPPING" -> properties.put("initial_hosts", hosts);
                    case "FD_ALL3" -> {
                        properties.put("timeout", Long.toString(failureTimeout));
                    }
                    default -> { }
                }
            }
            return new JChannel(config);
        }
    }

    /**
     * Picks which of the two listed servers this machine is.
     *
     * @param configured bind address, preferred when both listed addresses are local
     * @param server1 first listed address
     * @param server2 second listed address
     * @return listed address that belongs to this machine
     */
    private static String ownAddress(String configured, String server1, String server2) throws Exception {
        var local = new ArrayList<String>();
        for (String address : List.of(server1, server2)) {
            if (NetworkInterface.getByInetAddress(InetAddress.getByName(address)) != null) {
                local.add(address);
            }
        }
        if (local.contains(configured)) {
            return configured;
        }
        if (local.size() != 1) {
            throw new IllegalStateException("network.properties lists " + server1 + " and " + server2
                    + "; exactly one must be an address of this machine (check ipconfig)");
        }
        return local.getFirst();
    }
}
