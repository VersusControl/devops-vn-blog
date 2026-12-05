package com.example.demo;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.security.autoconfigure.actuate.web.servlet.EndpointRequest;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.security.config.Customizer;
import org.springframework.security.config.annotation.web.builders.HttpSecurity;
import org.springframework.security.web.SecurityFilterChain;

@Configuration
public class SecurityConfig {

    // demo.fallback=permit        -> everything that isn't Actuator is public (the common pattern)
    // demo.fallback=authenticated -> deny by default: only /hello is public, the rest needs a login
    @Value("${demo.fallback:permit}")
    private String fallback;

    @Bean
    SecurityFilterChain securityFilterChain(HttpSecurity http) throws Exception {
        http.authorizeHttpRequests(auth -> {
            auth.requestMatchers(EndpointRequest.toAnyEndpoint()).hasRole("ADMIN");
            if ("authenticated".equals(fallback)) {
                auth.requestMatchers("/hello").permitAll();
                auth.anyRequest().authenticated();
            } else {
                auth.anyRequest().permitAll();
            }
        }).httpBasic(Customizer.withDefaults());
        return http.build();
    }
}
